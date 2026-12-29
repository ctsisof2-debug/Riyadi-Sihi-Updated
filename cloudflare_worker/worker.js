// Cloudflare Worker Proxy for Riyadi Sihi (برنامج رياضي صحي)
// Tries gemini-2.0-flash first, and automatically falls back to gemini-1.5-flash.
// In Worker Settings -> Variables and Secrets, add Secret: GEMINI_API_KEY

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

      const payload = {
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
      };

      const models = ["gemini-3.5-flash-lite", "gemini-3.5-flash", "gemini-3.0-flash"];
      let lastStatus = 500;
      let lastError = null;

      for (const model of models) {
        const geminiUrl =
          `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent?key=${env.GEMINI_API_KEY}`;

        const geminiRes = await fetch(geminiUrl, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(payload),
        });

        const data = await geminiRes.json();
        if (geminiRes.ok) {
          const text =
            data?.candidates?.[0]?.content?.parts?.[0]?.text?.toString()?.trim() || "";
          return new Response(JSON.stringify({ text, model }), {
            status: 200,
            headers: { ...corsHeaders, "Content-Type": "application/json" },
          });
        }

        lastStatus = geminiRes.status;
        lastError = data;
      }

      return new Response(JSON.stringify({ error: lastError }), {
        status: lastStatus,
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
