/**
 * Galma Club — Supabase network relay (Cloudflare Worker)
 *
 * This worker forwards only Galma's public Supabase API routes.
 * It does NOT contain or store any Supabase keys or user credentials.
 * Deploy on Cloudflare Workers Free; use the resulting *.workers.dev URL
 * as the Supabase URL in the Galma frontend after testing.
 */
const SUPABASE_ORIGIN = "https://xglxikkyjmbtyctybvfq.supabase.co";
const ALLOWED_ORIGINS = new Set([
  "https://galma-club.ru",
  "https://www.galma-club.ru"
]);
const ALLOWED_PREFIXES = [
  "/auth/v1/",
  "/rest/v1/",
  "/realtime/v1/",
  "/storage/v1/",
  "/functions/v1/",
  "/graphql/v1/"
];

export default {
  async fetch(request) {
    const url = new URL(request.url);
    const origin = request.headers.get("Origin");

    // Reject browser calls from unrelated sites.
    if (origin && !ALLOWED_ORIGINS.has(origin)) {
      return new Response("Forbidden", { status: 403 });
    }

    // Never turn this into a general-purpose open proxy.
    if (!ALLOWED_PREFIXES.some(prefix => url.pathname.startsWith(prefix))) {
      return new Response("Not found", { status: 404 });
    }

    // Handle CORS preflight at the relay, without a second network round trip.
    if (request.method === "OPTIONS") {
      const headers = new Headers({
        "Access-Control-Allow-Methods": "GET, HEAD, POST, PUT, PATCH, DELETE, OPTIONS",
        "Access-Control-Allow-Headers":
          request.headers.get("Access-Control-Request-Headers") || "apikey, authorization, content-type, x-client-info, prefer",
        "Access-Control-Max-Age": "86400",
        "Vary": "Origin"
      });
      if (origin && ALLOWED_ORIGINS.has(origin)) {
        headers.set("Access-Control-Allow-Origin", origin);
        headers.set("Access-Control-Allow-Credentials", "true");
      }
      return new Response(null, { status: 204, headers });
    }

    const upstreamUrl = new URL(url.pathname + url.search, SUPABASE_ORIGIN);
    const upstreamRequest = new Request(upstreamUrl.toString(), request);
    const upstreamResponse = await fetch(upstreamRequest);

    // WebSocket upgrade responses must be returned untouched.
    if (request.headers.get("Upgrade")?.toLowerCase() === "websocket") {
      return upstreamResponse;
    }

    const responseHeaders = new Headers(upstreamResponse.headers);
    if (origin && ALLOWED_ORIGINS.has(origin)) {
      responseHeaders.set("Access-Control-Allow-Origin", origin);
      responseHeaders.set("Access-Control-Allow-Credentials", "true");
      responseHeaders.set(
        "Access-Control-Expose-Headers",
        "Content-Range, Content-Location, X-Total-Count, X-Supabase-Api-Version"
      );
    }
    responseHeaders.append("Vary", "Origin");

    return new Response(upstreamResponse.body, {
      status: upstreamResponse.status,
      statusText: upstreamResponse.statusText,
      headers: responseHeaders
    });
  }
};
