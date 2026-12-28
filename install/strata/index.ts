import { Plugin } from "@opencode/plugin"
import { execFile, spawn } from "node:child_process"
import { once } from "node:events"
import { homedir } from "node:os"
import { promisify } from "node:util"

const run = promisify(execFile)

async function dispatch(helper: string, name: string, request: Request) {
  const child = spawn(helper, [name, "--lease"])
  let error = ""
  child.stderr.on("data", data => { error += data })
  child.stdin.on("error", () => {})
  const closed = once(child, "close")
  const deadline = new AbortController()
  const signal = AbortSignal.any([request.signal, deadline.signal])
  const timer = setTimeout(() => deadline.abort(), 900_000)
  try {
    const ready = await Promise.race([
      once(child.stdout, "data", {signal}).then(([data]) => data.toString().trim()),
      closed.then(() => ""),
    ])
    if (ready !== "ready") throw new Error(error.trim() || "Local engine unavailable")
    // OpenCode 2.6.7 allows a native response. Keep the lease until headers;
    // response streaming remains protected by socket and runner checks.
    return await fetch(request, {signal, redirect: "error"})
  } finally {
    clearTimeout(timer)
    child.stdin.end()
  }
}

const endpoints = new Map([
  ["http://127.0.0.1:8081/v1/chat/completions", "strata"],
  ["http://127.0.0.1:10100/inference/v1/chat/completions", "magnitude"],
  ["http://127.0.0.1:11434/v1/chat/completions", "ollama"],
])

function target(engine: string, model: string) {
  if (engine === "ollama" && /^mimo-v2\.6:(latest|agent(64|128|256)k)$/.test(model)) return model
  if (engine === "strata" && model === "mistral-5-nano-95b-iq2-xxs") return "mistral"
  if (engine === "magnitude") {
    if (model === "hf:ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF/Qwen4-35B-A3B-GSQ-RCO-IQ2_S-00001-of-00002.gguf") return "qwen"
    if (model === "hf:magnitudedev/NemoChonk-Nano-95B-A7B-Preview-GGUF/IQ2_XXS/NemoChonk-Nano-95B-A7B-Preview-IQ2_XXS.gguf") return "nano"
  }
  throw new Error("Unmanaged local model; verify the provider modelID")
}

// Limit only consecutive identical MiMo reads within the current turn.
function repeatedRead(messages: any[]) {
  const tail = messages.slice(-6)
  if (tail.length !== 6) return false
  const call = tail[0].tool_calls?.[0]?.function
  return call?.name === "read" && tail.every((m, i) => i % 2
    ? m.role === "tool" && m.content === tail[1].content
    : m.role === "assistant" && m.tool_calls?.length === 1 &&
      m.tool_calls[0].function?.name === "read" && m.tool_calls[0].function.arguments === call.arguments)
}

export default Plugin.define({
  id: "local-inference-switch",
  async setup(ctx) {
    let last: {session: string, name: string} | undefined
    const helper = `${homedir()}/.local/bin/local-model`
    async function release(session: string, kind: string) {
      if (kind !== "primary" || last?.session !== session) return
      const { name } = last
      last = undefined
      try {
        await run(helper, [name, "--release"])
      } catch {
        console.warn("Local model busy or unavailable; cloud request continues")
      }
    }

    await ctx.session.hook("http.request", async event => {
      const { request, kind } = event
      const url = new URL(request.url)
      const engine = endpoints.get(url.origin + url.pathname.replace(/\/$/, ""))
      if (request.method !== "POST") return
      if (!engine) return release(event.sessionID, kind)
      const body = await request.clone().json()
      const name = target(engine, body.model)
      if (engine === "ollama" && kind === "primary" && repeatedRead(body.messages)) {
        delete body.tools
        delete body.tool_choice
        event.request = new Request(request, {body: JSON.stringify(body)})
        event.request.headers.delete("content-length")
      }
      event.request.headers.set("connection", "close")
      event.response = await dispatch(helper, name, event.request)
      if (kind === "primary") last = {session: event.sessionID, name}
    })
    await ctx.session.hook("experimental.ws.handshake", event => release(event.sessionID, event.kind))
  },
})
