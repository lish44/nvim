/**
 * nvim-env pi extension: lets Neovim talk to this pi session.
 *
 * Each pi process listens on a Unix socket in a private directory
 * (mode 0700, default ~/.cache/pi-nvim, override with PI_NVIM_DIR):
 *
 *   <pid>.sock   socket, mode 0600
 *   <pid>.json   metadata used by nvim to find the session for its cwd
 *
 * Protocol: one JSON object per line, one JSON response line per request.
 *
 *   {"type":"ping"}                -> {"ok":true,"idle":true,"cwd":"...","name":"..."}
 *   {"type":"fill","text":"..."}   -> appends text to the input editor without sending
 *   {"type":"send","text":"..."}   -> sends a user message (queued as follow-up while busy)
 *
 * No timers, no polling, no keybindings. Resources live from session_start to session_shutdown.
 */

import * as fs from "node:fs";
import * as net from "node:net";
import * as os from "node:os";
import * as path from "node:path";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";

const PROTOCOL_VERSION = 1;
const MAX_REQUEST_BYTES = 1024 * 1024;

type Request = { type?: unknown; text?: unknown };
type Response = Record<string, unknown> & { ok: boolean };

export function socketDir(env: NodeJS.ProcessEnv = process.env): string {
	if (env.PI_NVIM_DIR) return env.PI_NVIM_DIR;
	return path.join(os.homedir(), ".cache", "pi-nvim");
}

/** Create the directory if needed and make sure only the current user can use it. */
function ensurePrivateDir(dir: string): void {
	fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
	const st = fs.lstatSync(dir);
	if (!st.isDirectory() || st.isSymbolicLink()) {
		throw new Error(`${dir} is not a directory`);
	}
	if (typeof process.getuid === "function" && st.uid !== process.getuid()) {
		throw new Error(`${dir} is owned by another user`);
	}
	if ((st.mode & 0o077) !== 0) fs.chmodSync(dir, 0o700);
}

function removeQuietly(file: string): void {
	try {
		fs.unlinkSync(file);
	} catch {
		// already gone
	}
}

export default function (pi: ExtensionAPI) {
	let server: net.Server | undefined;
	let ctx: ExtensionContext | undefined;
	let files: { sock: string; meta: string } | undefined;

	function writeMeta(): void {
		if (!files || !ctx) return;
		const meta = {
			version: PROTOCOL_VERSION,
			pid: process.pid,
			cwd: ctx.cwd,
			name: ctx.sessionManager.getSessionName() ?? null,
			sessionId: ctx.sessionManager.getSessionId(),
			tmuxPane: process.env.TMUX_PANE ?? null,
			socket: files.sock,
			startedAt: new Date().toISOString(),
		};
		const tmp = `${files.meta}.tmp`;
		fs.writeFileSync(tmp, `${JSON.stringify(meta)}\n`, { mode: 0o600 });
		fs.renameSync(tmp, files.meta);
	}

	function handle(req: Request): Response {
		if (!ctx) return { ok: false, error: "pi session is not ready" };
		switch (req.type) {
			case "ping":
				return {
					ok: true,
					version: PROTOCOL_VERSION,
					idle: ctx.isIdle(),
					cwd: ctx.cwd,
					name: ctx.sessionManager.getSessionName() ?? null,
				};
			case "fill": {
				if (typeof req.text !== "string") return { ok: false, error: "text must be a string" };
				if (!ctx.hasUI) return { ok: false, error: "pi has no interactive editor in this mode" };
				const current = ctx.ui.getEditorText();
				const next = current.trim() ? `${current.replace(/\s+$/, "")}\n\n${req.text}` : req.text;
				ctx.ui.setEditorText(next);
				return { ok: true };
			}
			case "send": {
				if (typeof req.text !== "string" || !req.text.trim()) {
					return { ok: false, error: "text must be a non-empty string" };
				}
				const idle = ctx.isIdle();
				if (idle) pi.sendUserMessage(req.text);
				else pi.sendUserMessage(req.text, { deliverAs: "followUp" });
				return { ok: true, queued: !idle };
			}
			default:
				return { ok: false, error: `unknown request type: ${String(req.type)}` };
		}
	}

	function onConnection(conn: net.Socket): void {
		let buffer = "";
		conn.setEncoding("utf8");
		conn.on("data", (chunk: string) => {
			buffer += chunk;
			if (buffer.length > MAX_REQUEST_BYTES) {
				conn.end(`${JSON.stringify({ ok: false, error: "request too large" })}\n`);
				conn.destroy();
				return;
			}
			let nl = buffer.indexOf("\n");
			while (nl !== -1) {
				const line = buffer.slice(0, nl).trim();
				buffer = buffer.slice(nl + 1);
				if (line) {
					let res: Response;
					try {
						res = handle(JSON.parse(line) as Request);
					} catch (err) {
						res = { ok: false, error: err instanceof Error ? err.message : String(err) };
					}
					conn.write(`${JSON.stringify(res)}\n`);
				}
				nl = buffer.indexOf("\n");
			}
		});
		conn.on("error", () => conn.destroy());
	}

	function stop(): void {
		server?.close();
		server = undefined;
		if (files) {
			removeQuietly(files.sock);
			removeQuietly(files.meta);
			files = undefined;
		}
		ctx = undefined;
	}

	pi.on("session_start", async (_event, startCtx) => {
		stop();
		ctx = startCtx;
		if (ctx.mode !== "tui") return; // only interactive sessions can be driven from nvim
		try {
			const dir = socketDir();
			ensurePrivateDir(dir);
			files = { sock: path.join(dir, `${process.pid}.sock`), meta: path.join(dir, `${process.pid}.json`) };
			removeQuietly(files.sock); // stale socket from a previous process with the same pid
			const srv = net.createServer(onConnection);
			await new Promise<void>((resolve, reject) => {
				srv.once("error", reject);
				srv.listen(files!.sock, () => {
					srv.off("error", reject);
					resolve();
				});
			});
			fs.chmodSync(files.sock, 0o600);
			server = srv;
			writeMeta();
		} catch (err) {
			stop();
			ctx = startCtx;
			if (startCtx.hasUI) {
				startCtx.ui.notify(`nvim bridge disabled: ${err instanceof Error ? err.message : String(err)}`, "warning");
			}
		}
	});

	pi.on("session_info_changed", async () => {
		try {
			writeMeta();
		} catch {
			// metadata is best effort
		}
	});

	pi.on("session_shutdown", async () => {
		stop();
	});
}
