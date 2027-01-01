/// <reference types="vite/client" />
import { SlidersHorizontal } from "lucide-react";
import { t, type Locale } from "./i18n";
import deepseek from "./assets/providers/deepseek.svg?raw";
import qwen from "./assets/providers/qwen.svg?raw";
import openai from "./assets/providers/openai.svg?raw";
import kimi from "./assets/providers/kimi.svg?raw";
import glm from "./assets/providers/zhipu.svg?raw";
import doubao from "./assets/providers/doubao.svg?raw";
import hunyuan from "./assets/providers/hunyuan.svg?raw";
import siliconflow from "./assets/providers/siliconcloud.svg?raw";
import gemini from "./assets/providers/gemini.svg?raw";

const anthropic = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" width="1em" height="1em" fill="currentColor"><path d="M13.83 4h2.85L22 20h-2.92l-1.15-3.42H12.5L11.35 20H8.48L13.83 4zm1.42 4.18-1.92 5.76h3.82l-1.9-5.76zM7.15 4h2.7L4.92 20H2L7.15 4z"/></svg>`;

// Trusted, locally bundled brand geometry. Brand marks are not action icons.
// Keep one mapping so pickers and future connection lists cannot drift apart.
const marks: Readonly<Record<string, string>> = {
  deepseek,
  qwen,
  openai,
  anthropic,
  kimi,
  glm,
  doubao,
  hunyuan,
  siliconflow,
  gemini,
};

export function ProviderIcon({ id }: { id: string }) {
  const mark = marks[id];
  return (
    <span
      aria-hidden="true"
      data-provider-icon={id}
      style={{
        display: "inline-flex",
        alignItems: "center",
        justifyContent: "center",
        width: 20,
        height: 20,
        flex: "0 0 20px",
        fontSize: 20,
        lineHeight: 1,
        color: "var(--ink)",
      }}
    >
      {mark ? (
        <span
          style={{ display: "inline-flex" }}
          dangerouslySetInnerHTML={{ __html: mark }}
        />
      ) : (
        <SlidersHorizontal size={18} strokeWidth={1.8} />
      )}
    </span>
  );
}

export const providers = [
  ["deepseek", "DeepSeek", "https://api.deepseek.com"],
  ["qwen", "Qwen", "https://dashscope.aliyuncs.com/compatible-mode/v1"],
  ["openai", "OpenAI", "https://api.openai.com/v1"],
  ["kimi", "Kimi", "https://api.moonshot.cn/v1"],
  ["glm", "GLM", "https://open.bigmodel.cn/api/paas/v4"],
  ["doubao", "Doubao", "https://ark.cn-beijing.volces.com/api/v3"],
  ["hunyuan", "Tencent Hunyuan", "https://api.hunyuan.cloud.tencent.com/v1"],
  ["siliconflow", "SiliconFlow", "https://api.siliconflow.cn/v1"],
  [
    "gemini",
    "Gemini",
    "https://generativelanguage.googleapis.com/v1beta/openai",
  ],
  ["custom", "Custom", ""],
] as const;

const providerKeys = {
  qwen: "provider.qwen",
  glm: "provider.glm",
  doubao: "provider.doubao",
  hunyuan: "provider.hunyuan",
  siliconflow: "provider.siliconflow",
  custom: "provider.custom",
} as const;

export function providerLabel(id: string, locale?: Locale): string {
  const key = providerKeys[id as keyof typeof providerKeys];
  if (key) return t(key, undefined, locale);
  const found = providers.find((p) => p[0] === id);
  return found ? found[1] : id;
}
