/**
 * Test-only pi extension: records every user message to $PI_NVIM_CAPTURE and
 * handles it without calling a model. F12 clears the input editor.
 */
import * as fs from "node:fs";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

export default function (pi: ExtensionAPI) {
	pi.on("input", async (event) => {
		const file = process.env.PI_NVIM_CAPTURE;
		if (file) fs.appendFileSync(file, `${JSON.stringify({ source: event.source, text: event.text })}\n`);
		return { action: "handled" };
	});
	pi.registerShortcut("f12", {
		description: "Clear editor (tests)",
		handler: async (ctx) => {
			ctx.ui.setEditorText("");
		},
	});
}
