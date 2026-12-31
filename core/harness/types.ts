export interface ToolCallEntry {
  startedAt?: number;
  elapsedMs?: number;
  id: string;
  name: string;
  summary: string;
  status: 'running' | 'done' | 'error';
  detail?: string;
  /** Linked child session ID when this tool call delegated work to a child session. */
  childSessionId?: string;
}

export interface LocalAgentInstance {
  engine: LocalAgentKind;
  id: string;
  label: string;
}

export interface LocalAgentInfo {
  kind: LocalAgentKind;
  id?: string;
  label: string;
  protocol: string;
  executable: string | null;
  env?: Record<string, string>;
  codexHome?: string;
  installed: boolean;
  supported: boolean;
  models: LocalAgentModelOption[];
  defaultModel: string | null;
  nativeControls?: NativeSelect[];
}

export type LocalAgentKind = 'codex' | 'antigravity' | 'opencode' | 'claude' | 'cursor';

export interface LocalAgentModelOption {
  id: string;
  label: string;
  efforts?: string[];
  defaultEffort?: string;
}

export interface NativeSelect {
  id: string;
  name: string;
  category?: string;
  currentValue?: string;
  options: Array<{ value: string; name: string }>;
}

export type ThinkingEffort = string;

export interface ChatMessage { usage: Record<string, number | boolean | undefined> }
