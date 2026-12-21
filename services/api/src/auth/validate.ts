import { BadRequestException } from "@nestjs/common";

/** Structural subset of a Zod schema, so the API does not need its
 *  own zod copy; schemas live in @clinicflow/shared. Issue paths are
 *  PropertyKey[] in Zod 4 (string | number | symbol). */
export interface BodySchema<T> {
  safeParse: (body: unknown) =>
    | { success: true; data: T }
    | {
        success: false;
        error: { issues: Array<{ path: Array<PropertyKey>; message: string }> };
      };
}

/** Parse a request body with a shared Zod schema or fail with 400. */
export function parseBody<T>(schema: BodySchema<T>, body: unknown): T {
  const result = schema.safeParse(body);
  if (!result.success) {
    throw new BadRequestException({
      message: "validation failed",
      issues: result.error.issues.map((issue) => ({
        path: issue.path.map((segment) => String(segment)).join("."),
        message: issue.message,
      })),
    });
  }
  return result.data;
}
