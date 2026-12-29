// Cloudflare Worker Proxy for Riyadi Sihi (برنامج رياضي صحي)
// 1. Deploy this code at https://workers.cloudflare.com (Free plan).
// 2. In Worker Settings -> Variables and Secrets, add a Secret named:
//    GEMINI_API_KEY = <your free Google AI Studio key from aistudio.google.com/apikey>
// 3. Copy your Worker URL (e.g. https://riyadi-sihi-ai.yourname.workers.dev)
//    and send it to the app so all users get Gemini 2.5 Flash with zero setup!

export default {
  async fetch(request, env) {
    const corsHeaders = {
      "Access-Control-Allow-Origin": "*",
      "Access-Control-Allow-Methods": "POST, OPTIONS",
      "Access-Control-Allow-Headers": "Content-Type",
    };

    if (request.method === "OPTIONS") {
      return new Response(null, { headers: corsHeaders });
    }

    if (request.method !== "POST") {
      return new Response(
        JSON.stringify({ error: "Use POST method with JSON body." }),
        { status: 405, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    if (!env.GEMINI_API_KEY) {
      return new Response(
        JSON.stringify({ error: "GEMINI_API_KEY secret is not configured on Worker." }),
        { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    try {
      const body = await request.json();
      const prompt = (body.prompt || "").toString();
      const systemInstruction = (body.systemInstruction || "").toString();
      const temperature = typeof body.temperature === "number" ? body.temperature : 0.4;
      const jsonOutput = Boolean(body.jsonOutput);

      const generationConfig = {
        temperature,
        maxOutputTokens: 1024,
      };
      if (jsonOutput) {
        generationConfig.responseMimeType = "application/json";
      }

      const geminiUrl =
        `https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent?key=${env.GEMINI_API_KEY}`;

      const geminiRes = await fetch(geminiUrl, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          systemInstruction: {
            parts: [{ text: systemInstruction }],
          },
          contents: [
            {
              role: "user",
              parts: [{ text: prompt }],
            },
          ],
          generationConfig,
        }),
      });

      const data = await geminiRes.json();
      if (!geminiRes.ok) {
        return new Response(JSON.stringify({ error: data }), {
          status: geminiRes.status,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        });
      }

      const text =
        data?.candidates?.[0]?.content?.parts?.[0]?.text?.toString()?.trim() || "";

      return new Response(JSON.stringify({ text }), {
        status: 200,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    } catch (err) {
      return new Response(JSON.stringify({ error: String(err) }), {
        status: 500,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }
  },
};
