// Supabase Edge Runtime supplies this host API. All request handling uses web APIs.
declare const Deno: {
  env: { get(name: string): string | undefined };
  serve(handler: (request: Request) => Promise<Response>): void;
};

type Action = "create" | "email" | "password" | "deactivate" | "reactivate" | "toggle_stock_permission";
type Profile = { role: string; active: boolean; can_view_stock?: boolean };
const actions: readonly string[] = ["create", "email", "password", "deactivate", "reactivate", "toggle_stock_permission"];
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function reply(status: number, message: string): Response {
  return Response.json({ message }, { status });
}

Deno.serve(async (request: Request): Promise<Response> => {
  if (request.method !== "POST") return reply(405, "Use POST.");
  const authorization = request.headers.get("Authorization");
  if (!authorization || !/^Bearer \S+$/i.test(authorization)) return reply(401, "Sign in again.");

  try {
    const url = Deno.env.get("SUPABASE_URL");
    const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !key) throw new Error("Missing server configuration");
    const headers = { apikey: key, Authorization: "Bearer " + key, "Content-Type": "application/json" };

    const caller = await fetch(url + "/auth/v1/user", { headers: { apikey: key, Authorization: authorization } });
    if (caller.status === 401 || caller.status === 403) return reply(401, "Sign in again.");
    if (!caller.ok) throw new Error("Identity unavailable");
    const { id: callerId } = await caller.json();

    async function profile(id: string): Promise<Profile | undefined> {
      if (!uuid.test(id)) return undefined;
      const query = new URLSearchParams({ id: "eq." + id, select: "role,active" });
      const result = await fetch(url + "/rest/v1/scanner_users?" + query, { headers });
      if (!result.ok) throw new Error("Profile unavailable");
      return (await result.json())[0];
    }

    const admin = await profile(callerId);
    if (admin?.role !== "super_admin" || !admin.active) return reply(403, "Administrator access required.");

    const body = await request.json().catch(() => null);
    if (!body || !actions.includes(body.action)) return reply(400, "Unknown action.");
    const action: Action = body.action;

    const email = typeof body.email === "string" ? body.email.trim() : "";
    if ((action === "create" || action === "email") && !email) return reply(400, "Enter an email.");
    if ((action === "create" || action === "password") && (typeof body.password !== "string" || !body.password)) {
      return reply(400, "Enter a password.");
    }

    if (action === "create") {
      const createRes = await fetch(url + "/auth/v1/admin/users", {
        method: "POST",
        headers,
        body: JSON.stringify({
          email,
          password: body.password,
          email_confirm: true,
          app_metadata: { scanner_managed: true },
        }),
      });

      if (!createRes.ok) {
        if (createRes.status >= 500) throw new Error("Auth unavailable");
        const failure = await createRes.json().catch(() => ({}));
        if (["email_exists", "user_already_exists"].includes(failure.error_code ?? failure.code)) {
          return reply(409, "Email already exists. Refresh the list and reactivate the original account if inactive.");
        }
        return reply(400, "Check the email and password requirements, then retry.");
      }

      const newUser = await createRes.json();
      if (!newUser?.id) throw new Error("User ID unavailable");

      const dbRes = await fetch(url + "/rest/v1/scanner_users", {
        method: "POST",
        headers: { ...headers, Prefer: "resolution=merge-duplicates" },
        body: JSON.stringify({
          id: newUser.id,
          email: newUser.email ?? email,
          role: "operator",
          active: true,
        }),
      });

      if (!dbRes.ok) {
        throw new Error("Could not register user profile");
      }

      return reply(200, "Account saved.");
    }

    if (typeof body.id !== "string" || !uuid.test(body.id)) return reply(400, "Select an account.");
    const target = await profile(body.id);
    if (!target) return reply(404, "Account not found.");
    if (target.role === "super_admin" && !(action === "password" && body.id === callerId)) {
      return reply(403, "The administrator account is protected.");
    }

    if (action === "password") {
      const pwdRes = await fetch(url + "/auth/v1/admin/users/" + body.id, {
        method: "PUT",
        headers,
        body: JSON.stringify({ password: body.password }),
      });
      if (!pwdRes.ok) return reply(400, "Password update failed. Verify password requirements.");
      return reply(200, "Password updated.");
    }

    if (action === "email") {
      const emailRes = await fetch(url + "/auth/v1/admin/users/" + body.id, {
        method: "PUT",
        headers,
        body: JSON.stringify({ email, email_confirm: true }),
      });
      if (!emailRes.ok) {
        const failure = await emailRes.json().catch(() => ({}));
        if (["email_exists", "user_already_exists"].includes(failure.error_code ?? failure.code)) {
          return reply(409, "Email already exists.");
        }
        return reply(400, "Email update failed.");
      }
      const profileRes = await fetch(url + "/rest/v1/scanner_users?id=eq." + body.id, {
        method: "PATCH",
        headers: { ...headers, Prefer: "return=representation" },
        body: JSON.stringify({ email }),
      });
      const profiles = profileRes.ok ? await profileRes.json().catch(() => null) : null;
      if (!Array.isArray(profiles) || profiles.length !== 1 || profiles[0]?.email !== email) {
        return reply(502, "Sign-in email updated, but the scanner profile could not be synchronized. Retry the email update.");
      }
      return reply(200, "Email updated.");
    }

    if (action === "toggle_stock_permission") {
      const canViewStock = Boolean(body.can_view_stock);
      const patchRes = await fetch(url + "/rest/v1/scanner_users?id=eq." + body.id, {
        method: "PATCH",
        headers,
        body: JSON.stringify({ can_view_stock: canViewStock }),
      });
      if (!patchRes.ok) throw new Error("Permission update failed");
      return reply(200, canViewStock ? "Stock Explorer access granted." : "Stock Explorer access revoked.");
    }

    if (action === "deactivate" || action === "reactivate") {
      const active = action === "reactivate";
      const patchRes = await fetch(url + "/rest/v1/scanner_users?id=eq." + body.id, {
        method: "PATCH",
        headers,
        body: JSON.stringify({ active }),
      });
      if (!patchRes.ok) throw new Error("Status update failed");
      if (active) {
        // Clear any legacy ban_duration in GoTrue when reactivated
        await fetch(url + "/auth/v1/admin/users/" + body.id, {
          method: "PUT",
          headers,
          body: JSON.stringify({ ban_duration: "none" }),
        }).catch(() => null);
      }
      return reply(200, active ? "Operator reactivated." : "Operator deactivated.");
    }

    return reply(400, "Unknown action.");
  } catch {
    return reply(503, "Could not confirm the change. Refresh accounts before retrying.");
  }
});
export {};
