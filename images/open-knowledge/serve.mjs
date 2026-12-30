// OpenKnowledge v1 only serves loopback: it listens on 127.0.0.1 and refuses
// any other Host. This starts it there and proxies the pod's port to it,
// presenting a loopback Host and Origin, and putting the public address back
// into the URLs it hands to browsers.
//
// The upstream check guards against DNS rebinding, so the proxy keeps one of its
// own: only the Host of OK_EXTERNAL_URL gets through (probes aside). It adds no
// authentication; that stays in front of the pod.
import { spawn } from "node:child_process";
import http from "node:http";
import net from "node:net";

if (!process.env.OK_EXTERNAL_URL) {
  console.error("[serve] OK_EXTERNAL_URL is required, e.g. https://cos.example.com");
  process.exit(1);
}
const external = new URL(process.env.OK_EXTERNAL_URL);
const port = Number(process.env.PORT ?? 8080);
const upstream = { host: "127.0.0.1", port: 8791 };
const authority = `${upstream.host}:${upstream.port}`;
const publicWs = `${external.protocol === "https:" ? "wss:" : "ws:"}//${external.host}`;
const probes = new Set(["/healthz", "/readyz"]);

const allowed = (req) => probes.has(req.url) || req.headers.host === external.host;

// An Origin other than the public one passes through unchanged, so that the
// server still refuses cross-site requests.
function toUpstream(headers) {
  const out = { ...headers, host: authority };
  if (out.origin === external.origin) out.origin = `http://${authority}`;
  delete out["accept-encoding"];
  for (const name of Object.keys(out)) {
    if (name === "forwarded" || name.startsWith("x-forwarded-")) delete out[name];
  }
  return out;
}

const toPublic = (body) =>
  body.replaceAll(`ws://${authority}`, publicWs).replaceAll(`http://${authority}`, external.origin);

const proxy = http.createServer((req, res) => {
  if (!allowed(req)) {
    res.writeHead(403, { "content-type": "text/plain" }).end("Host not allowed\n");
    return;
  }
  const forward = http.request(
    { ...upstream, method: req.method, path: req.url, headers: toUpstream(req.headers) },
    (answer) => {
      // Only JSON is rewritten. Everything else, event streams included, is
      // piped through as it arrives.
      if (!/[/+]json\b/.test(answer.headers["content-type"] ?? "")) {
        res.writeHead(answer.statusCode, answer.headers);
        answer.pipe(res);
        return;
      }
      const chunks = [];
      answer.on("data", (chunk) => chunks.push(chunk));
      answer.on("end", () => {
        const body = Buffer.from(toPublic(Buffer.concat(chunks).toString()));
        const headers = { ...answer.headers, "content-length": body.length };
        delete headers["transfer-encoding"];
        res.writeHead(answer.statusCode, headers).end(body);
      });
    },
  );
  forward.on("error", () => {
    if (!res.headersSent) res.writeHead(502);
    res.end();
  });
  res.on("close", () => forward.destroy());
  req.pipe(forward);
});

proxy.on("upgrade", (req, client, head) => {
  client.on("error", () => client.destroy());
  if (!allowed(req)) {
    client.end("HTTP/1.1 403 Forbidden\r\nConnection: close\r\n\r\n");
    return;
  }
  const server = net.connect(upstream.port, upstream.host, () => {
    const lines = Object.entries(toUpstream(req.headers)).map(([name, value]) => `${name}: ${value}`);
    server.write(`${req.method} ${req.url} HTTP/1.1\r\n${lines.join("\r\n")}\r\n\r\n`);
    server.write(head);
    server.pipe(client);
    client.pipe(server);
  });
  server.on("error", () => client.destroy());
  client.on("close", () => server.destroy());
});

const child = spawn(
  "openknowledge",
  ["start", "--no-open-browser", "--idle-shutdown", "off", "--port", String(upstream.port)],
  { stdio: "inherit" },
);
// The pod lives and dies with the server.
child.on("exit", (code) => process.exit(code ?? 1));
for (const signal of ["SIGTERM", "SIGINT"]) process.on(signal, () => child.kill(signal));

proxy.listen(port, "0.0.0.0");
