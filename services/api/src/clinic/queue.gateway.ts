import type { IncomingMessage, Server } from "node:http";
import { WebSocket, WebSocketServer } from "ws";
import { principalHasPermission, type AuthService, type Principal } from "../auth/auth.service";
import { verifyAccessToken } from "../auth/crypto";
import type { QueueEvent, QueueEvents } from "./queue-events";
import type { ClinicStore } from "./store";

/**
 * Live queue WebSocket gateway (plain `ws`, standard WebSocket
 * protocol so the Flutter client needs no socket.io dependency).
 *
 * Connect:  ws://host/api/v1/queue/stream?token=<accessToken>
 *           (or Authorization: Bearer header where supported)
 * Subscribe: {"type":"subscribe","facilityId":"...","queueId":"...",
 *             "audience":"staff"|"display"}
 * Events:   {"type":"queue.updated","action":"called", ...payload}
 *
 * Auth is checked on connect (token + live session/membership, same
 * as HTTP) and again per subscription: staff audience needs
 * queue.manage for the facility, display audience needs queue.manage
 * or appointments.manage. Display payloads never contain patient
 * identity. Rooms are organization+facility(+queue) scoped, so a
 * socket can only ever receive its own organization's events.
 */

export interface QueueSocket {
  readyState: number;
  send(data: string): void;
  close(code?: number, reason?: string): void;
  on(event: "message", listener: (data: Buffer | string) => void): void;
  on(event: "close", listener: () => void): void;
}

interface Subscription {
  socket: QueueSocket;
  principal: Principal;
  facilityId: string;
  queueId: string | null;
  audience: "staff" | "display";
}

const OPEN = 1;

export class QueueGateway {
  private readonly subscriptions = new Set<Subscription>();
  private server: WebSocketServer | null = null;

  constructor(
    private readonly auth: AuthService,
    private readonly store: ClinicStore,
    events: QueueEvents,
  ) {
    events.subscribe((event) => this.broadcast(event));
  }

  /** Attach to the Nest HTTP server (called from main.ts). */
  attach(httpServer: Server): void {
    this.server = new WebSocketServer({ noServer: true });
    httpServer.on("upgrade", (request: IncomingMessage, socket, head) => {
      const url = new URL(request.url ?? "/", "http://localhost");
      if (url.pathname !== "/api/v1/queue/stream") {
        socket.destroy();
        return;
      }
      this.server?.handleUpgrade(request, socket, head, (ws: WebSocket) => {
        void this.handleConnection(ws as unknown as QueueSocket, request);
      });
    });
  }

  private tokenFrom(request: IncomingMessage): string | null {
    const header = request.headers["authorization"];
    if (typeof header === "string" && header.startsWith("Bearer ")) {
      return header.slice("Bearer ".length);
    }
    const url = new URL(request.url ?? "/", "http://localhost");
    return url.searchParams.get("token");
  }

  async handleConnection(socket: QueueSocket, request: IncomingMessage): Promise<void> {
    const token = this.tokenFrom(request);
    const claims = token ? verifyAccessToken(token) : null;
    const principal = claims ? await this.auth.resolvePrincipal(claims) : null;
    if (!principal) {
      socket.close(4401, "unauthorized");
      return;
    }
    socket.send(JSON.stringify({ type: "connected", organizationId: principal.organizationId }));
    socket.on("message", (data) => {
      void this.handleMessage(socket, principal, data.toString());
    });
    socket.on("close", () => {
      for (const sub of this.subscriptions) {
        if (sub.socket === socket) this.subscriptions.delete(sub);
      }
    });
  }

  async handleMessage(socket: QueueSocket, principal: Principal, raw: string): Promise<void> {
    let message: {
      type?: string;
      facilityId?: string;
      queueId?: string;
      audience?: string;
    };
    try {
      message = JSON.parse(raw) as typeof message;
    } catch {
      socket.send(JSON.stringify({ type: "error", message: "invalid JSON" }));
      return;
    }
    if (message.type === "ping") {
      socket.send(JSON.stringify({ type: "pong" }));
      return;
    }
    if (message.type !== "subscribe" || !message.facilityId) {
      socket.send(JSON.stringify({ type: "error", message: "expected subscribe with facilityId" }));
      return;
    }
    const audience = message.audience === "display" ? "display" : "staff";
    const facility = await this.store.withTenant(principal.organizationId, (tx) =>
      tx.findFacility(principal.organizationId, message.facilityId as string),
    );
    if (!facility) {
      socket.send(JSON.stringify({ type: "error", message: "facility not found" }));
      return;
    }
    const allowed =
      audience === "staff"
        ? principalHasPermission(principal, "queue.manage", facility.id)
        : principalHasPermission(principal, "queue.manage", facility.id) ||
          principalHasPermission(principal, "appointments.manage", facility.id);
    if (!allowed) {
      socket.send(JSON.stringify({ type: "error", message: "missing queue permission" }));
      return;
    }
    // One subscription per socket+facility; re-subscribe replaces.
    for (const sub of this.subscriptions) {
      if (sub.socket === socket && sub.facilityId === facility.id) {
        this.subscriptions.delete(sub);
      }
    }
    this.subscriptions.add({
      socket,
      principal,
      facilityId: facility.id,
      queueId: message.queueId ?? null,
      audience,
    });
    socket.send(
      JSON.stringify({
        type: "subscribed",
        facilityId: facility.id,
        queueId: message.queueId ?? null,
        audience,
      }),
    );
  }

  broadcast(event: QueueEvent): void {
    for (const sub of this.subscriptions) {
      if (sub.socket.readyState !== OPEN) continue;
      if (sub.principal.organizationId !== event.organizationId) continue;
      if (sub.facilityId !== event.facilityId) continue;
      if (sub.queueId && sub.queueId !== event.queueId) continue;
      const payload = sub.audience === "display" ? event.display : event.staff;
      sub.socket.send(
        JSON.stringify({
          type: event.type,
          action: event.action,
          facilityId: event.facilityId,
          queueId: event.queueId,
          at: event.at,
          ...payload,
        }),
      );
    }
  }

  /** Test/ops visibility into live subscriptions. */
  subscriptionCount(): number {
    return this.subscriptions.size;
  }
}
