import {execFileSync} from 'node:child_process';
import path from 'node:path';
import {resolveLocalAgent, resolveNativeWrapperExe} from './agents.ts';

const id = process.argv[2];
if (!/^ses_[a-zA-Z0-9]{12,80}$/.test(id)) throw Error('Invalid temporary session');
const local = await resolveLocalAgent('opencode');
if (!local?.executable) throw Error('OpenCode unavailable');
const command = await resolveNativeWrapperExe(local.executable,
  [path.join('node_modules', 'opencode-ai', 'bin', 'opencode.exe')]);
execFileSync(command, ['session', 'delete', id], {
  windowsHide: true, timeout: 20000, stdio: 'pipe',
  shell: process.platform === 'win32' && /\.(cmd|bat)$/i.test(command),
});
