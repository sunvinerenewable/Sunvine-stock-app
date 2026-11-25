declare const Deno: {
  env: { get(name: string): string | undefined };
  serve(handler: (request: Request) => Promise<Response>): void;
};

const repository = "suryachauhan6985-pixel/sunvine-scanner-bridge";
const github = "https://api.github.com/repos/" + repository;
const apkName = /^Sunvine-Scanner-([1-9]\d{0,9})\.apk$/;
const responseHeaders = { "Cache-Control": "no-store" };

function failure(status: number, message: string) {
  return Response.json({ message }, { status, headers: responseHeaders });
}

Deno.serve(async (request) => {
  if (request.method !== "POST") return failure(405, "Use POST.");
  const authorization = request.headers.get("Authorization");
  if (!authorization || !/^Bearer \S+$/i.test(authorization)) {
    return failure(401, "Sign in again.");
  }

  try {
    const url = Deno.env.get("SUPABASE_URL");
    const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const token = Deno.env.get("SCANNER_RELEASE_GITHUB_TOKEN");
    if (!url || !key || !token) return failure(503, "Updates are unavailable.");

    const identity = await fetch(url + "/auth/v1/user", {
      headers: { apikey: key, Authorization: authorization },
    });
    if (identity.status === 401 || identity.status === 403) {
      return failure(401, "Sign in again.");
    }
    if (!identity.ok) return failure(503, "Identity verification is unavailable.");
    const { id } = await identity.json();
    const query = new URLSearchParams({ id: "eq." + id, select: "active" });
    const profile = await fetch(url + "/rest/v1/scanner_users?" + query, {
      headers: { apikey: key, Authorization: "Bearer " + key },
    });
    if (!profile.ok) return failure(503, "Scanner access could not be checked.");
    const [user] = await profile.json();
    if (user?.active !== true) return failure(403, "An active scanner account is required.");

    const body = await request.json().catch(() => null);
    if (body?.action !== "check" && body?.action !== "download") {
      return failure(400, "Unknown update action.");
    }
    const headers = { Authorization: "Bearer " + token, Accept: "application/vnd.github+json" };
    const release = await fetch(github + "/releases/latest", { headers, redirect: "error" });
    if (release.status === 404) return failure(404, "No release is available.");
    if (!release.ok) return failure(502, "GitHub release lookup failed.");

    const { assets, tag_name, body: notes } = await release.json();
    const apks = assets.filter((asset: { name: string }) => apkName.test(asset.name));
    if (apks.length !== 1) return failure(502, "The release must contain one versioned APK.");
    const [apk] = apks;
    if (!/^sha256:[0-9a-f]{64}$/.test(apk.digest) ||
        !Number.isSafeInteger(apk.id) || !Number.isSafeInteger(apk.size) || apk.size <= 0) {
      return failure(502, "APK release metadata is invalid.");
    }
    const versionCode = Number(apkName.exec(apk.name)![1]);
    if (body.action === "check") {
      return Response.json({
        versionCode,
        version: tag_name,
        notes: typeof notes === "string" ? notes.slice(0, 4000) : "",
        size: apk.size,
        sha256: apk.digest.slice(7),
      }, { headers: responseHeaders });
    }
    if (body.versionCode !== versionCode) {
      return failure(409, "The release changed. Check for updates again.");
    }

    const download = await fetch(github + "/releases/assets/" + apk.id, {
      headers: { ...headers, Accept: "application/octet-stream" },
      redirect: "manual",
    });
    const location = download.headers.get("Location");
    if (download.status === 302 && location) {
      const target = new URL(location);
      if (target.origin === "https://release-assets.githubusercontent.com" &&
          !target.username && !target.password) {
        return Response.json({ url: target.href }, { headers: responseHeaders });
      }
    }
    await download.body?.cancel();
    return failure(502, "GitHub did not provide a supported APK download link.");
  } catch {
    return failure(503, "Updates are temporarily unavailable.");
  }
});
