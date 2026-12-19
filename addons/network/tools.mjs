import http from "node:http";
import fs from "node:fs";
import { Type } from "typebox";

const GATEWAY_BASE = process.env.PI_WEB_GATEWAY_URL || "http://127.0.0.1:8080";
const STOP_BASALT_FLAG = "/workspace/.pi-lite/stop-basalt.flag";

// Resolve only inside Pi. Never ask the Windows bridge to open a supplied path.
function referenceImage(file) {
  const resolved = fs.realpathSync(file);
  if (!["/workspace/projects/", "/workspace/outputs/images/"].some(p => resolved.startsWith(p))) {
    throw new Error("Use a reference in /workspace/projects or /workspace/outputs/images");
  }
  const stat = fs.statSync(resolved);
  if (!stat.isFile() || stat.size > 12 * 1024 * 1024) throw new Error("Use a regular image up to 12 MiB");
  return fs.readFileSync(resolved).toString("base64");
}

function postGateway(reqPath, payload, signal, timeoutMs = 900000) {
  return new Promise((resolve, reject) => {
    const url = new URL(`${GATEWAY_BASE}${reqPath}`);
    const body = Buffer.from(JSON.stringify(payload), "utf8");
    const req = http.request(
      {
        hostname: url.hostname,
        port: Number(url.port || 80),
        path: `${url.pathname}${url.search}`,
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Content-Length": body.length,
        },
      },
      (res) => {
        const chunks = [];
        res.on("data", (c) => chunks.push(c));
        res.on("end", () => {
          const text = Buffer.concat(chunks).toString("utf8");
          let data;
          try {
            data = JSON.parse(text);
          } catch {
            data = { error: text || `HTTP ${res.statusCode}` };
          }
          if (!res.statusCode || res.statusCode < 200 || res.statusCode >= 300) {
            reject(new Error(data.error || `Gateway returned HTTP ${res.statusCode}`));
            return;
          }
          resolve(data);
        });
      },
    );
    req.setTimeout(timeoutMs, () => {
      req.destroy(new Error(`Gateway request timed out after ${Math.round(timeoutMs / 1000)}s`));
    });
    const onAbort = () => req.destroy(new Error("Request aborted"));
    if (signal) {
      if (signal.aborted) {
        onAbort();
        return;
      }
      signal.addEventListener("abort", onAbort, { once: true });
    }
    req.on("close", () => signal?.removeEventListener("abort", onAbort));
    req.on("error", reject);
    req.end(body);
  });
}

export default function webToolsExtension(pi) {
  const has=name=>(process.env.FEATURES||'').split(',').includes(name);
  pi.registerCommand("stop", {
    description: "Exit Pi and request shutdown of a stack-owned backend.",
    handler: async (_args, ctx) => {
      try {
        fs.mkdirSync("/workspace/.pi-lite", { recursive: true });
        fs.writeFileSync(STOP_BASALT_FLAG, new Date().toISOString());
        ctx.ui.notify("/stop: exiting Pi — requesting shutdown if owned.", "info");
      } catch (err) {
        ctx.ui.notify(`/stop: failed to write flag (${err?.message ?? err}); Basalt may stay loaded.`, "error");
      }
      ctx.shutdown();
    },
  });

  if(has("web")) pi.registerTool({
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

  if(has("web")) pi.registerTool({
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


  if(has("browser")) pi.registerTool({
    name:"browser",label:"Browser",description:"Render one public HTML page without scripts or subresources. Use a final URL. Save screenshot in outputs/browser.",
    parameters:Type.Object({url:Type.String()}),
    async execute(id, args, signal) {
      const {text,png}=await postGateway("/browser",args,signal);
      const file="/workspace/outputs/browser/page-"+Date.now()+".png";
      fs.writeFileSync(file,Buffer.from(png,"base64"),{flag:"wx"});
      return {content:[{type:"text",text:file+"\n"+text}],details:{file}};
    }
  });
  if(has("image")) pi.registerTool({
    name:"generate_image",label:"Generate image",description:"Create an image in outputs/images. With the Qwen image pack use standard, turbo, edit (input_image), or pose (input_image and pose_image). References are copied to local ComfyUI input. Only use user-selected references.",
    parameters:Type.Object({
      prompt:Type.String(),width:Type.Optional(Type.Integer()),height:Type.Optional(Type.Integer()),
      seed:Type.Optional(Type.Integer()),steps:Type.Optional(Type.Integer({minimum:4,maximum:50})),
      workflow:Type.Optional(Type.Union(["standard","turbo","edit","pose"].map(x=>Type.Literal(x)))),
      input_image:Type.Optional(Type.String({description:"Workspace PNG/JPEG/WebP under projects or outputs/images"})),
      pose_image:Type.Optional(Type.String({description:"Second workspace reference for pose only"})),
      negative_prompt:Type.Optional(Type.String()),
      loras:Type.Optional(Type.Array(Type.String(),{maxItems:7,description:"Override preset with ordered installed aliases, e.g. turbo, pose3, pose11. Omit to use preset."})),
      lora_strength:Type.Optional(Type.Number({minimum:0,maximum:2}))
    }),
    async execute(id,args,signal){
      const {input_image,pose_image,...payload}=args;
      if(input_image) payload.input_data=referenceImage(input_image);
      if(pose_image) payload.pose_data=referenceImage(pose_image);
      const result=await postGateway("/image/generate",payload,signal);
      return {content:[{type:"text",text:result.workspace_path||JSON.stringify(result)}],details:result};
    }
  });
  if(has("git-clone")) pi.registerTool({
    name: "git_clone",
    label: "Git Clone Repo",
    description:
      "Clone a public https:// Git repository (e.g. GitHub, Hugging Face, GitLab) into /workspace via the sandbox gateway.",
    promptSnippet: "Clone a public https:// git repository into /workspace",
    promptGuidelines: [
      "Use git_clone whenever the user asks to download or clone a Git repository; direct `git clone` in bash cannot access the internet because network is blocked inside the sandbox.",
      "Always pass a public https:// repository URL and an optional dest under repos/incoming (default: repos/incoming/<repo-name>).",
    ],
    parameters: Type.Object({
      url: Type.String({ description: "Public https:// Git repository URL (e.g. https://github.com/owner/repo)" }),
      dest: Type.Optional(
        Type.String({ description: "New checkout under repos/incoming (default: repos/incoming/<repo-name>)" }),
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
