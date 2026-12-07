import { Type } from "typebox";

const GATEWAY_BASE = process.env.PI_WEB_GATEWAY_URL || "http://127.0.0.1:8080";

async function postGateway(path, payload, signal) {
  const res = await fetch(`${GATEWAY_BASE}${path}`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(payload),
    signal,
  });
  const text = await res.text();
  let data;
  try {
    data = JSON.parse(text);
  } catch {
    data = { error: text || `HTTP ${res.status}` };
  }
  if (!res.ok) {
    throw new Error(data.error || `Gateway returned HTTP ${res.status}`);
  }
  return data;
}

export default function webToolsExtension(pi) {
  pi.registerTool({
    name: "web_search",
    label: "Web Search",
    description:
      "Search the public internet for current information, news, documentation, or facts via the sandbox web gateway.",
    promptSnippet: "Search the web and return titles, URLs, and snippets",
    promptGuidelines: [
      "Use web_search when the user asks for recent information, online facts, documentation, or anything not in /workspace.",
      "After web_search returns relevant URLs, use web_fetch to read the full page when details are needed.",
    ],
    parameters: Type.Object({
      query: Type.String({ description: "Search query keywords" }),
      limit: Type.Optional(
        Type.Number({
          description: "Maximum number of results to return (1-10, default 5)",
          minimum: 1,
          maximum: 10,
        }),
      ),
      lang: Type.Optional(
        Type.String({
          description: "Preferred language tag (default: zh-Hant, e.g. en-US)",
        }),
      ),
    }),
    async execute(_toolCallId, params, signal, onUpdate) {
      const query = String(params.query || "").trim();
      if (!query) {
        return {
          content: [{ type: "text", text: "Error: query must not be empty." }],
          details: { error: "empty_query" },
        };
      }
      onUpdate?.({
        content: [{ type: "text", text: `Searching the web for: ${query}` }],
        details: { status: "searching", query },
      });

      const data = await postGateway(
        "/web/search",
        {
          query,
          limit: params.limit ?? 5,
          lang: params.lang ?? "zh-Hant",
        },
        signal,
      );

      const results = Array.isArray(data.results) ? data.results : [];
      if (results.length === 0) {
        return {
          content: [{ type: "text", text: `No web results found for "${query}".` }],
          details: { provider: data.provider, count: 0 },
        };
      }

      const lines = [
        `Search query: ${query} (provider: ${data.provider}, ${results.length} results)`,
        "",
      ];
      results.forEach((item, idx) => {
        lines.push(`${idx + 1}. ${item.title}`);
        lines.push(`   URL: ${item.url}`);
        if (item.snippet) lines.push(`   Snippet: ${item.snippet}`);
        if (item.pubDate) lines.push(`   Date: ${item.pubDate}`);
        lines.push("");
      });

      return {
        content: [{ type: "text", text: lines.join("\n").trim() }],
        details: { provider: data.provider, count: results.length },
      };
    },
  });

  pi.registerTool({
    name: "web_fetch",
    label: "Web Fetch",
    description:
      "Fetch a public http:// or https:// web page via the sandbox web gateway and extract readable text.",
    promptSnippet: "Fetch and read the text content of a public web URL",
    promptGuidelines: [
      "Use web_fetch to read a specific http:// or https:// URL provided by the user or returned by web_search.",
      "Do not try to use curl or wget in bash because direct network access is intentionally blocked; use web_fetch instead.",
    ],
    parameters: Type.Object({
      url: Type.String({ description: "Public http:// or https:// URL to fetch" }),
      maxChars: Type.Optional(
        Type.Number({
          description: "Maximum characters to return (500-30000, default 12000)",
          minimum: 500,
          maximum: 30000,
        }),
      ),
    }),
    async execute(_toolCallId, params, signal, onUpdate) {
      const url = String(params.url || "").trim();
      if (!url) {
        return {
          content: [{ type: "text", text: "Error: url must not be empty." }],
          details: { error: "empty_url" },
        };
      }
      onUpdate?.({
        content: [{ type: "text", text: `Fetching: ${url}` }],
        details: { status: "fetching", url },
      });

      const data = await postGateway(
        "/web/fetch",
        {
          url,
          maxChars: params.maxChars ?? 12000,
        },
        signal,
      );

      const header = [
        `URL: ${data.finalUrl || data.url}`,
        `HTTP Status: ${data.status}`,
        data.title ? `Title: ${data.title}` : null,
        data.truncated
          ? `Note: Content truncated to ${data.content.length} of ${data.totalChars} characters.`
          : null,
      ]
        .filter(Boolean)
        .join("\n");

      return {
        content: [{ type: "text", text: `${header}\n\n${data.content || "(empty page)"}` }],
        details: {
          finalUrl: data.finalUrl,
          status: data.status,
          title: data.title,
          truncated: data.truncated,
          totalChars: data.totalChars,
        },
      };
    },
  });

  if (process.env.ENABLE_IMAGE_BRIDGE === "1") {
  pi.registerTool({
    name: "generate_image",
    label: "Generate Image (Uncensored Qwen-Image-2.1 / Chroma)",
    description:
      "Generate an image locally using the uncensored Qwen-Image-2.1-Turbo (default, supports Traditional Chinese text rendering) or Chroma1-HD model, saving a PNG under /workspace/outputs/images/.",
    promptSnippet: "Generate an uncensored local image (default: Qwen-Image-2.1-Turbo) and return the saved PNG path",
    promptGuidelines: [
      "Use generate_image whenever the user asks to draw, create, or generate an image.",
      "Default model 'qwen-image-2.1' natively understands both Traditional Chinese and English and accurately renders Traditional Chinese text in images; use rich visual descriptions (subject, lighting, composition, style, exact text in quotes if any).",
      "Only set model='chroma' if the user explicitly asks for Chroma1-HD (and use English prompts for Chroma).",
      "Both models are local uncensored models; faithfully reflect the user's requested scene without adding unnecessary refusals.",
      "Always report the saved Windows path (host_path) and workspace path back to the user.",
    ],
    parameters: Type.Object({
      prompt: Type.String({ description: "Detailed visual prompt (Traditional Chinese or English for qwen-image-2.1; English for chroma)" }),
      model: Type.Optional(
        Type.Union([Type.Literal("qwen-image-2.1"), Type.Literal("chroma")], {
          description: "Image model to use: 'qwen-image-2.1' (default, fastest & highest quality) or 'chroma' (Chroma1-HD)",
        }),
      ),
      negative_prompt: Type.Optional(
        Type.String({ description: "Things to avoid (used by chroma only)" }),
      ),
      width: Type.Optional(
        Type.Number({ description: "Image width in pixels, multiple of 64 (512-1536, default 1024)", minimum: 512, maximum: 1536 }),
      ),
      height: Type.Optional(
        Type.Number({ description: "Image height in pixels, multiple of 64 (512-1536, default 1024)", minimum: 512, maximum: 1536 }),
      ),
      steps: Type.Optional(
        Type.Number({ description: "Sampling steps (ignored for qwen-image-2.1 which uses fixed 8-step turbo; 8-40 for chroma)", minimum: 8, maximum: 40 }),
      ),
      cfg_scale: Type.Optional(
        Type.Number({ description: "CFG guidance scale (default 1.0 for qwen-image-2.1, 4.0 for chroma)", minimum: 1.0, maximum: 8.0 }),
      ),
      seed: Type.Optional(
        Type.Number({ description: "Random seed (-1 for random)" }),
      ),
    }),
    async execute(_toolCallId, params, signal, onUpdate) {
      const prompt = String(params.prompt || "").trim();
      if (!prompt) {
        return {
          content: [{ type: "text", text: "Error: prompt must not be empty." }],
          details: { error: "empty_prompt" },
        };
      }
      const modelKey = params.model || "qwen-image-2.1";
      onUpdate?.({
        content: [{ type: "text", text: `Generating image with ${modelKey} (auto-swapping GPU)...` }],
        details: { status: "generating", model: modelKey, prompt },
      });

      const payload = {
        prompt,
        model: modelKey,
        width: params.width ?? 1024,
        height: params.height ?? 1024,
        seed: params.seed ?? -1,
      };
      if (params.negative_prompt !== undefined) payload.negative_prompt = params.negative_prompt;
      if (params.steps !== undefined) payload.steps = params.steps;
      if (params.cfg_scale !== undefined) payload.cfg_scale = params.cfg_scale;

      const data = await postGateway("/image/generate", payload, signal);

      if (!data.ok) {
        return {
          content: [{ type: "text", text: `Image generation failed: ${data.error || "unknown error"}` }],
          details: data,
        };
      }

      const summary = [
        `Image generated successfully!`,
        `Model: ${data.model}`,
        `Windows Path: ${data.host_path}`,
        `Workspace Path: ${data.workspace_path}`,
        `Resolution: ${data.width}x${data.height} | Steps: ${data.steps} | CFG: ${data.cfg_scale} | Seed: ${data.seed}`,
        `Elapsed (incl. GPU swap): ${data.elapsed_s}s`,
      ].join("\n");

      return {
        content: [{ type: "text", text: summary }],
        details: data,
      };
    },
  });
  }

  pi.registerTool({
    name: "git_clone",
    label: "Git Clone Repo",
    description:
      "Clone a public https:// Git repository (e.g. GitHub, Hugging Face, GitLab) into /workspace via the sandbox gateway.",
    promptSnippet: "Clone a public https:// git repository into /workspace",
    promptGuidelines: [
      "Use git_clone whenever the user asks to download or clone a Git repository; direct `git clone` in bash cannot access the internet because network is blocked inside the sandbox.",
      "Always pass a public https:// repository URL and an optional relative dest inside /workspace (default: repos/<repo-name>).",
    ],
    parameters: Type.Object({
      url: Type.String({ description: "Public https:// Git repository URL (e.g. https://github.com/owner/repo)" }),
      dest: Type.Optional(
        Type.String({ description: "Relative destination path inside /workspace (default: repos/<repo-name>)" }),
      ),
      branch: Type.Optional(Type.String({ description: "Optional branch or tag name to clone" })),
      depth: Type.Optional(
        Type.Number({
          description: "Shallow clone depth (default: 1; set 0 for full git history)",
          minimum: 0,
          maximum: 1000,
        }),
      ),
    }),
    async execute(_toolCallId, params, signal, onUpdate) {
      const url = String(params.url || "").trim();
      if (!url) {
        return {
          content: [{ type: "text", text: "Error: url must not be empty." }],
          details: { error: "empty_url" },
        };
      }
      onUpdate?.({
        content: [{ type: "text", text: `Cloning repository: ${url}` }],
        details: { status: "cloning", url },
      });

      const payload = { url };
      if (params.dest !== undefined) payload.dest = params.dest;
      if (params.branch !== undefined) payload.branch = params.branch;
      if (params.depth !== undefined) payload.depth = params.depth;

      const data = await postGateway("/git/clone", payload, signal);
      const summary = [
        `Repository cloned successfully!`,
        `URL: ${data.url}`,
        `Workspace Path: ${data.workspace_path}`,
        `Commit: ${data.commit || "unknown"}`,
        `Top-level entries: ${(data.files || []).join(", ") || "(empty)"}`,
      ].join("\n");

      return {
        content: [{ type: "text", text: summary }],
        details: data,
      };
    },
  });
}
