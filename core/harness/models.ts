import type { LocalAgentKind } from './types.ts';
import { detectAllInstances, listModels, UnknownHarnessInstanceError } from './agents.ts';

if (process.argv[2] === 'detect') {
  const result = await detectAllInstances();
  console.log(JSON.stringify(result));
} else {
  const engine = process.argv[2] as LocalAgentKind;
  const nativeId = process.argv[3];
  try {
    const rows = await listModels(engine, nativeId);
    console.log(JSON.stringify({
      models: rows.map(row => row.id),
      efforts: Object.fromEntries(rows.filter(r => r.efforts?.length).map(r => [r.id, r.efforts])),
    }));
  } catch (error) {
    if (error instanceof UnknownHarnessInstanceError) {
      process.stderr.write(error.message + '\n');
      process.exitCode = 1;
    } else {
      throw error;
    }
  }
}
