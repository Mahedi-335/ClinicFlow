/**
 * In-process queue event bus. SchedulingService publishes after the
 * database transaction commits; the WebSocket gateway forwards to
 * subscribed sockets. Two payloads per event: `staff` (fuller, for
 * authorized staff) and `display` (privacy-safe waiting-room data:
 * token + status + practitioner + room, never patient identity).
 * Multi-instance fan-out (Redis pub/sub) is a Phase 10 concern.
 */

export interface QueueEvent {
  type: "queue.updated";
  action: "checked_in" | "called" | "recalled" | "skipped" | "serving" | "completed" | "cancelled";
  organizationId: string;
  facilityId: string;
  queueId: string;
  at: string;
  staff: Record<string, unknown>;
  display: Record<string, unknown>;
}

type Listener = (event: QueueEvent) => void;

export class QueueEvents {
  private readonly listeners = new Set<Listener>();

  subscribe(listener: Listener): () => void {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  }

  publish(event: QueueEvent): void {
    for (const listener of this.listeners) {
      try {
        listener(event);
      } catch {
        // A broken subscriber must never break a queue operation.
      }
    }
  }
}

export const QUEUE_EVENTS = "QUEUE_EVENTS";
