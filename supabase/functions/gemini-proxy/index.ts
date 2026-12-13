// AI proxy — keeps API keys server-side so they never ship in the web bundle
// or APK. The app calls this with the signed-in user's JWT.
//
// Deploy with "Verify JWT with legacy secret" DISABLED. That switch only knows
// tokens signed the old way; projects made since sign them with rotating keys,
// so leaving it on turns real users away. [userIdFrom] asks the auth server
// instead, and nobody it does not recognise gets any further.
//
// Flow per request:
//   1. Per-user daily cap (AI_DAILY_LIMIT, default 50) via the ai_usage table
//      — fails open if the table/function isn't set up yet.
//   2. Gemini. On quota/error/empty answer →
//   3. Groq fallback (OpenAI-compatible), if GROQ_API_KEY is set.
//
// Secrets to set (Edge Functions → Secrets):
//   GEMINI_API_KEY   — your Google AI Studio key
//   GEMINI_MODEL     — optional, defaults below
//   GROQ_API_KEY     — optional fallback key from console.groq.com
//   GROQ_MODEL       — optional, defaults to llama-3.3-70b-versatile
//   AI_DAILY_LIMIT   — optional, calls per user per day, defaults to 50

import { serve } from "https://deno.land/std@0.224.0/http/server.ts";

const KEY = Deno.env.get("GEMINI_API_KEY") ?? "";
const MODEL = Deno.env.get("GEMINI_MODEL") ?? "gemini-3.1-flash-lite";
const GROQ_KEY = Deno.env.get("GROQ_API_KEY") ?? "";
const GROQ_MODEL = Deno.env.get("GROQ_MODEL") ?? "llama-3.3-70b-versatile";
const DAILY_LIMIT = Number(Deno.env.get("AI_DAILY_LIMIT") ?? "50");

// Browsers preflight cross-origin requests that carry Authorization headers;
// without these headers (and an OPTIONS handler) the web app's calls die with
// "Failed to fetch" before ever reaching the function.
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

/** The project's server key. New-style keys arrive as a JSON map by name; the
 * old service_role key is only a fallback, as Supabase retires those in 2027. */
function serverKey(): string {
  try {
    const keys = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}");
    if (keys?.default) return String(keys.default);
  } catch {
    // Not set, or not JSON: fall through.
  }
  return Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
}

/** The signed-in user's id, or null for anyone the auth server does not know.
 * Never read out of the token itself: nothing before this has checked it, and
 * the project's public key — which ships inside the app — is not a user. */
async function userIdFrom(req: Request): Promise<string | null> {
  const url = Deno.env.get("SUPABASE_URL");
  const key = serverKey();
  const token = (req.headers.get("authorization") ?? "")
    .replace(/^Bearer\s+/i, "");
  if (!url || !key || token.split(".").length !== 3) return null;
  try {
    const res = await fetch(`${url}/auth/v1/user`, {
      headers: { apikey: key, Authorization: `Bearer ${token}` },
    });
    if (!res.ok) return null;
    return (await res.json())?.id ?? null;
  } catch {
    return null;
  }
}

/** Atomically bump today's counter; null when metering isn't available. */
async function bumpUsage(userId: string): Promise<number | null> {
  const url = Deno.env.get("SUPABASE_URL");
  const key = serverKey();
  if (!url || !key) return null;
  try {
    const res = await fetch(`${url}/rest/v1/rpc/increment_ai_usage`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        apikey: key,
        // Only the old keys are JWTs; a new one is refused as a bearer token.
        ...(key.startsWith("eyJ") ? { Authorization: `Bearer ${key}` } : {}),
      },
      body: JSON.stringify({ uid: userId }),
    });
    if (!res.ok) return null;
    return Number(await res.json());
  } catch {
    return null;
  }
}

type Image = { mimeType: string; data: string };

async function askGemini(
  system: string,
  prompt: string,
  temperature: number,
  maxTokens: number,
  image: Image | null,
): Promise<string | null> {
  if (!KEY) return null;
  try {
    const res = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/${MODEL}:generateContent?key=${KEY}`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          system_instruction: { parts: [{ text: system }] },
          contents: [{
            parts: image
              ? [
                { inline_data: { mime_type: image.mimeType, data: image.data } },
                { text: prompt },
              ]
              : [{ text: prompt }],
          }],
          generationConfig: {
            temperature,
            topK: 32,
            topP: 0.95,
            maxOutputTokens: maxTokens,
          },
        }),
      },
    );
    const data = await res.json();
    const text = data?.candidates?.[0]?.content?.parts?.[0]?.text ?? "";
    if (!res.ok || !String(text).trim()) return null;
    return String(text).trim();
  } catch {
    return null;
  }
}

async function askGroq(
  system: string,
  prompt: string,
  temperature: number,
): Promise<string | null> {
  if (!GROQ_KEY) return null;
  try {
    const res = await fetch("https://api.groq.com/openai/v1/chat/completions", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${GROQ_KEY}`,
      },
      body: JSON.stringify({
        model: GROQ_MODEL,
        messages: [
          ...(system.trim() ? [{ role: "system", content: system }] : []),
          { role: "user", content: prompt },
        ],
        temperature: Math.min(temperature, 2),
        max_tokens: 220,
      }),
    });
    if (!res.ok) return null;
    const data = await res.json();
    const text = data?.choices?.[0]?.message?.content ?? "";
    return String(text).trim() || null;
  } catch {
    return null;
  }
}

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS });
  }
  try {
    if (req.method !== "POST") {
      return new Response(JSON.stringify({ error: "POST only" }), {
        status: 405,
        headers: CORS,
      });
    }
    if (!KEY && !GROQ_KEY) {
      return new Response(JSON.stringify({ error: "no AI key configured" }), {
        status: 500,
        headers: CORS,
      });
    }
    const payload = await req.json();
    const system = String(payload?.system ?? "");
    const prompt = String(payload?.prompt ?? "");
    const temperature = Number(payload?.temperature ?? 0.4);
    // A list of transactions read off a screenshot needs far more than the
    // one-line answers everything else asks for. Capped so nobody can ask for
    // an unbounded reply.
    const maxTokens = Math.min(
      Math.max(Number(payload?.maxTokens ?? 220) || 220, 1),
      2048,
    );
    const rawImage = payload?.image;
    const image: Image | null = rawImage &&
        typeof rawImage.data === "string" &&
        /^image\/(png|jpe?g|webp|heic|heif)$/.test(String(rawImage.mimeType))
      ? { mimeType: String(rawImage.mimeType), data: rawImage.data }
      : null;
    if (!prompt.trim()) {
      return new Response(JSON.stringify({ error: "missing prompt" }), {
        status: 400,
        headers: CORS,
      });
    }

    // No user, no AI — otherwise anyone who found this URL could spend the
    // quota with no cap at all.
    const uid = await userIdFrom(req);
    if (!uid) {
      return new Response(JSON.stringify({ error: "sign in to use AI" }), {
        status: 401,
        headers: CORS,
      });
    }
    const count = await bumpUsage(uid);
    if (count !== null && count > DAILY_LIMIT) {
      return new Response(
        JSON.stringify({
          error: "Daily AI limit reached — try again tomorrow.",
        }),
        { status: 429, headers: CORS },
      );
    }

    // Groq only reads text. Given an image request it would answer from the
    // prompt alone and invent transactions, so pictures get Gemini or nothing.
    const text = (await askGemini(system, prompt, temperature, maxTokens, image)) ??
      (image ? null : await askGroq(system, prompt, temperature));
    if (!text) {
      return new Response(
        JSON.stringify({ error: "all AI providers failed" }),
        { status: 502, headers: CORS },
      );
    }
    return new Response(JSON.stringify({ text }), {
      status: 200,
      headers: { ...CORS, "Content-Type": "application/json" },
    });
  } catch (e) {
    return new Response(JSON.stringify({ error: String(e) }), {
      status: 500,
      headers: CORS,
    });
  }
});
