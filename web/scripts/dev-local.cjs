// Starts the Vite dev server with the RNG warm-up that esbuild-wasm needs on the owner's PC
// (see CLAUDE.md, "Web app"). Arguments are passed on to Vite.
const { spawn } = require('child_process');
const path = require('path');

const web = path.join(__dirname, '..');
process.env.NODE_OPTIONS = `--require=${path.join(__dirname, 'prime-rng.cjs')}`;
const child = spawn(process.execPath, [path.join(web, 'node_modules/vite/bin/vite.js'), ...process.argv.slice(2)], {
  cwd: web,
  stdio: 'inherit',
});
child.on('exit', (code) => process.exit(code ?? 0));
