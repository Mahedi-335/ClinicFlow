import { isProduction } from "./crypto";

/**
 * Email delivery boundary. Phase 3 ships only a console/log dev
 * implementation; a real provider (SES/SMTP/etc.) plugs in here
 * without touching auth flows. Tokens are logged only outside
 * production, so local development can complete reset/invite flows.
 */
export interface EmailProvider {
  sendPasswordReset(email: string, token: string): Promise<void>;
  sendInvitation(email: string, organizationName: string, token: string): Promise<void>;
}

export const EMAIL_PROVIDER = "EMAIL_PROVIDER";

export class ConsoleEmailProvider implements EmailProvider {
  async sendPasswordReset(email: string, token: string): Promise<void> {
    if (isProduction()) {
      console.log(`[email] password reset requested for ${email} (token withheld)`);
      return;
    }
    console.log(`[email:dev] password reset for ${email}: token=${token}`);
  }

  async sendInvitation(email: string, organizationName: string, token: string): Promise<void> {
    if (isProduction()) {
      console.log(`[email] invitation to ${organizationName} for ${email} (token withheld)`);
      return;
    }
    console.log(`[email:dev] invitation to ${organizationName} for ${email}: token=${token}`);
  }
}
