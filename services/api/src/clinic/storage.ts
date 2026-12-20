import { createHash, createHmac, timingSafeEqual } from "node:crypto";

/**
 * Private document storage. Documents are never public: uploads go
 * through the API into a private bucket (S3-compatible) or the
 * in-memory dev store, and downloads use short-lived signed URLs.
 * The S3 implementation signs requests with AWS Signature V4
 * directly, so no SDK dependency is needed.
 */

export interface DocumentStorage {
  readonly kind: "memory" | "s3" | "unavailable";
  put(key: string, bytes: Buffer, mimeType: string): Promise<void>;
  /** Best-effort cleanup when metadata creation fails after upload. */
  delete(key: string): Promise<void>;
  /** Short-lived signed download URL (never a public URL). */
  signedDownloadUrl(
    key: string,
    expiresInSeconds: number,
    context: { organizationId: string; patientId: string; documentId: string; userId: string },
  ): Promise<string>;
  /** Memory store only: fetch bytes for the signed-token endpoint. */
  get?(key: string): Promise<Buffer | null>;
}

export class StorageUnavailableError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "StorageUnavailableError";
  }
}

function signingSecret(): string {
  const secret = process.env.DOCUMENT_SIGNING_SECRET ?? process.env.AUTH_JWT_SECRET;
  if (secret && secret.length >= 32) return secret;
  if (process.env.NODE_ENV === "production") {
    throw new StorageUnavailableError(
      "DOCUMENT_SIGNING_SECRET (or AUTH_JWT_SECRET) must be set in production",
    );
  }
  return "clinicflow-dev-only-document-signing-secret";
}

interface DownloadTokenPayload {
  key: string;
  organizationId: string;
  patientId: string;
  documentId: string;
  userId: string;
  exp: number;
}

export function signDownloadToken(payload: DownloadTokenPayload): string {
  const body = Buffer.from(JSON.stringify(payload), "utf8").toString("base64url");
  const signature = createHmac("sha256", signingSecret()).update(body).digest("base64url");
  return `${body}.${signature}`;
}

export function verifyDownloadToken(token: string): DownloadTokenPayload | null {
  const [body, signature] = token.split(".");
  if (!body || !signature) return null;
  const expected = createHmac("sha256", signingSecret()).update(body).digest("base64url");
  const given = Buffer.from(signature);
  const want = Buffer.from(expected);
  if (given.length !== want.length || !timingSafeEqual(given, want)) return null;
  try {
    const payload = JSON.parse(
      Buffer.from(body, "base64url").toString("utf8"),
    ) as DownloadTokenPayload;
    if (!payload.key || !payload.documentId || payload.exp * 1000 < Date.now()) return null;
    return payload;
  } catch {
    return null;
  }
}

/** Dev/test store. Bytes live in process memory; signed URLs point
 *  at the API's token download endpoint. */
export class MemoryDocumentStorage implements DocumentStorage {
  readonly kind = "memory" as const;
  private readonly objects = new Map<string, { bytes: Buffer; mimeType: string }>();

  async put(key: string, bytes: Buffer, mimeType: string): Promise<void> {
    this.objects.set(key, { bytes, mimeType });
  }

  async get(key: string): Promise<Buffer | null> {
    return this.objects.get(key)?.bytes ?? null;
  }

  async delete(key: string): Promise<void> {
    this.objects.delete(key);
  }

  async signedDownloadUrl(
    key: string,
    expiresInSeconds: number,
    context: { organizationId: string; patientId: string; documentId: string; userId: string },
  ): Promise<string> {
    const token = signDownloadToken({
      key,
      ...context,
      exp: Math.floor(Date.now() / 1000) + expiresInSeconds,
    });
    return `/api/v1/patient-documents/download/${token}`;
  }
}

export interface S3Config {
  endpoint: string;
  bucket: string;
  accessKey: string;
  secretKey: string;
  region: string;
}

const sha256Hex = (data: string | Buffer): string =>
  createHash("sha256").update(data).digest("hex");
const hmac = (key: string | Buffer, data: string): Buffer =>
  createHmac("sha256", key).update(data).digest();

function signingKey(secretKey: string, dateStamp: string, region: string): Buffer {
  const kDate = hmac(`AWS4${secretKey}`, dateStamp);
  const kRegion = hmac(kDate, region);
  const kService = hmac(kRegion, "s3");
  return hmac(kService, "aws4_request");
}

function amzDates(now: Date): { amzDate: string; dateStamp: string } {
  const amzDate = now.toISOString().replace(/[:-]|\.\d{3}/g, "");
  return { amzDate, dateStamp: amzDate.slice(0, 8) };
}

/** S3-compatible private storage (MinIO locally, S3 in production). */
export class S3DocumentStorage implements DocumentStorage {
  readonly kind = "s3" as const;

  constructor(private readonly config: S3Config) {}

  private objectUrl(key: string): URL {
    const base = this.config.endpoint.replace(/\/$/, "");
    return new URL(
      `${base}/${this.config.bucket}/${key.split("/").map(encodeURIComponent).join("/")}`,
    );
  }

  async put(key: string, bytes: Buffer, mimeType: string): Promise<void> {
    const url = this.objectUrl(key);
    const { amzDate, dateStamp } = amzDates(new Date());
    const payloadHash = sha256Hex(bytes);
    const canonicalHeaders =
      `content-type:${mimeType}\nhost:${url.host}\n` +
      `x-amz-content-sha256:${payloadHash}\nx-amz-date:${amzDate}\n`;
    const signedHeaders = "content-type;host;x-amz-content-sha256;x-amz-date";
    const canonicalRequest = [
      "PUT",
      url.pathname,
      "",
      canonicalHeaders,
      signedHeaders,
      payloadHash,
    ].join("\n");
    const scope = `${dateStamp}/${this.config.region}/s3/aws4_request`;
    const stringToSign = ["AWS4-HMAC-SHA256", amzDate, scope, sha256Hex(canonicalRequest)].join(
      "\n",
    );
    const signature = createHmac(
      "sha256",
      signingKey(this.config.secretKey, dateStamp, this.config.region),
    )
      .update(stringToSign)
      .digest("hex");
    const response = await fetch(url, {
      method: "PUT",
      headers: {
        "content-type": mimeType,
        "x-amz-content-sha256": payloadHash,
        "x-amz-date": amzDate,
        authorization:
          `AWS4-HMAC-SHA256 Credential=${this.config.accessKey}/${scope}, ` +
          `SignedHeaders=${signedHeaders}, Signature=${signature}`,
      },
      body: new Uint8Array(bytes),
    });
    if (!response.ok) {
      throw new StorageUnavailableError(
        `document storage upload failed with status ${response.status}`,
      );
    }
  }

  async delete(key: string): Promise<void> {
    const url = this.objectUrl(key);
    const { amzDate, dateStamp } = amzDates(new Date());
    const payloadHash = sha256Hex("");
    const canonicalHeaders =
      `host:${url.host}\n` + `x-amz-content-sha256:${payloadHash}\nx-amz-date:${amzDate}\n`;
    const signedHeaders = "host;x-amz-content-sha256;x-amz-date";
    const canonicalRequest = [
      "DELETE",
      url.pathname,
      "",
      canonicalHeaders,
      signedHeaders,
      payloadHash,
    ].join("\n");
    const scope = `${dateStamp}/${this.config.region}/s3/aws4_request`;
    const stringToSign = ["AWS4-HMAC-SHA256", amzDate, scope, sha256Hex(canonicalRequest)].join(
      "\n",
    );
    const signature = createHmac(
      "sha256",
      signingKey(this.config.secretKey, dateStamp, this.config.region),
    )
      .update(stringToSign)
      .digest("hex");
    await fetch(url, {
      method: "DELETE",
      headers: {
        "x-amz-content-sha256": payloadHash,
        "x-amz-date": amzDate,
        authorization:
          `AWS4-HMAC-SHA256 Credential=${this.config.accessKey}/${scope}, ` +
          `SignedHeaders=${signedHeaders}, Signature=${signature}`,
      },
    });
  }

  async signedDownloadUrl(key: string, expiresInSeconds: number): Promise<string> {
    const url = this.objectUrl(key);
    const { amzDate, dateStamp } = amzDates(new Date());
    const scope = `${dateStamp}/${this.config.region}/s3/aws4_request`;
    const params = new URLSearchParams({
      "X-Amz-Algorithm": "AWS4-HMAC-SHA256",
      "X-Amz-Credential": `${this.config.accessKey}/${scope}`,
      "X-Amz-Date": amzDate,
      "X-Amz-Expires": String(Math.min(Math.max(expiresInSeconds, 30), 3600)),
      "X-Amz-SignedHeaders": "host",
    });
    const canonicalQuery = [...params.entries()]
      .sort(([a], [b]) => a.localeCompare(b))
      .map(([k, v]) => `${encodeURIComponent(k)}=${encodeURIComponent(v)}`)
      .join("&");
    const canonicalRequest = [
      "GET",
      url.pathname,
      canonicalQuery,
      `host:${url.host}\n`,
      "host",
      "UNSIGNED-PAYLOAD",
    ].join("\n");
    const stringToSign = ["AWS4-HMAC-SHA256", amzDate, scope, sha256Hex(canonicalRequest)].join(
      "\n",
    );
    const signature = createHmac(
      "sha256",
      signingKey(this.config.secretKey, dateStamp, this.config.region),
    )
      .update(stringToSign)
      .digest("hex");
    return `${url.toString()}?${canonicalQuery}&X-Amz-Signature=${signature}`;
  }
}

export class UnavailableDocumentStorage implements DocumentStorage {
  readonly kind = "unavailable" as const;
  async put(): Promise<void> {
    throw new StorageUnavailableError("document storage is not configured");
  }
  async delete(): Promise<void> {
    // Nothing was stored.
  }
  async signedDownloadUrl(): Promise<string> {
    throw new StorageUnavailableError("document storage is not configured");
  }
}

/**
 * DOCUMENT_STORAGE=memory forces the dev store; =s3 requires the
 * S3_* variables. Default: S3 when fully configured, memory outside
 * production, fail-closed unavailable in production without S3.
 */
export function documentStorageFromEnv(env: NodeJS.ProcessEnv = process.env): DocumentStorage {
  const s3: S3Config | null =
    env.S3_ENDPOINT && env.S3_BUCKET && env.S3_ACCESS_KEY && env.S3_SECRET_KEY
      ? {
          endpoint: env.S3_ENDPOINT,
          bucket: env.S3_BUCKET,
          accessKey: env.S3_ACCESS_KEY,
          secretKey: env.S3_SECRET_KEY,
          region: env.S3_REGION ?? "us-east-1",
        }
      : null;
  if (env.DOCUMENT_STORAGE === "memory") return new MemoryDocumentStorage();
  if (env.DOCUMENT_STORAGE === "s3") {
    return s3 ? new S3DocumentStorage(s3) : new UnavailableDocumentStorage();
  }
  if (s3) return new S3DocumentStorage(s3);
  if (env.NODE_ENV === "production") return new UnavailableDocumentStorage();
  return new MemoryDocumentStorage();
}

export const DOCUMENT_STORAGE = "DOCUMENT_STORAGE";
