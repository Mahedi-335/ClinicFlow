import { Catch, HttpException, type ArgumentsHost, type ExceptionFilter } from "@nestjs/common";
import { redactSensitive } from "./production-config";

/**
 * Last-line error filter (Phase 10): known HTTP errors keep their
 * status and message; anything unexpected becomes a generic 500 so
 * stack traces, SQL text, file paths, and driver messages never
 * reach a client. The full error is logged server-side with
 * credential-shaped values redacted.
 */

interface ErrorResponse {
  status(code: number): ErrorResponse;
  json(body: unknown): void;
  setHeader?(name: string, value: string): void;
}

interface DomainErrorLike {
  statusCode: number;
  message: string;
  details?: Record<string, unknown>;
}

function isDomainError(error: unknown): error is DomainErrorLike {
  if (!error || typeof error !== "object") return false;
  const candidate = error as Partial<DomainErrorLike>;
  return (
    typeof candidate.statusCode === "number" &&
    candidate.statusCode >= 400 &&
    candidate.statusCode < 500 &&
    typeof candidate.message === "string"
  );
}

@Catch()
export class SafeErrorFilter implements ExceptionFilter {
  catch(exception: unknown, host: ArgumentsHost): void {
    const response = host.switchToHttp().getResponse<ErrorResponse>();

    if (exception instanceof HttpException) {
      const status = exception.getStatus();
      const body = exception.getResponse();
      response
        .status(status)
        .json(
          typeof body === "string"
            ? { statusCode: status, message: body }
            : (redactSensitive(body) as Record<string, unknown>),
        );
      return;
    }

    if (isDomainError(exception)) {
      response.status(exception.statusCode).json({
        statusCode: exception.statusCode,
        message: exception.message,
        ...(exception.details
          ? (redactSensitive(exception.details) as Record<string, unknown>)
          : {}),
      });
      return;
    }

    // Body-parser style errors carry a numeric status/type.
    const maybe = exception as { status?: unknown; type?: unknown } | null;
    if (maybe && maybe.status === 413) {
      response.status(413).json({ statusCode: 413, message: "request body too large" });
      return;
    }
    if (maybe && (maybe.status === 400 || maybe.type === "entity.parse.failed")) {
      response.status(400).json({ statusCode: 400, message: "request body is not valid JSON" });
      return;
    }

    const detail =
      exception instanceof Error ? `${exception.name}: ${exception.message}` : String(exception);
    console.error(`[api] unhandled error: ${String(redactSensitive(detail))}`);
    response.status(500).json({ statusCode: 500, message: "internal server error" });
  }
}
