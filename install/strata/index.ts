import { Plugin } from "@opencode/plugin"
import { execFile } from "node:child_process"
import { homedir } from "node:os"
import { promisify } from "node:util"

const run = promisify(execFile)

export default Plugin.define({
  id: "local-inference-switch",
  async setup(ctx) {
    await ctx.session.hook("http.request", async ({ request }) => {
      const url = new URL(request.url)
      const target = url.href === "http://127.0.0.1:8081/v1/chat/completions" ? "mistral"
        : url.href === "http://127.0.0.1:10100/inference/v1/chat/completions" ? "qwen" : null
      if (!target || request.method !== "POST") return
      await run(`${homedir()}/.local/bin/local-model`, [target, "--auto"])
    })
  },
})
