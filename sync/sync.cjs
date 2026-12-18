const fs = require("node:fs"),
  path = require("node:path"),
  http = require("node:http");
const { createHash, timingSafeEqual } = require("node:crypto");
const hash = (t) => createHash("sha256").update(t).digest();
function start({
  port = 8788,
  host = "127.0.0.1",
  dir = "./vaults",
  users = {},
  allowed = ["http://127.0.0.1:8765"],
} = {}) {
  if (
    !Object.keys(users).length ||
    Object.values(users).some((t) => typeof t !== "string" || t.length < 24)
  )
    throw Error(
      "Set DESK_USERS to JSON with a unique random token (24+ characters) per account",
    );
  fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
  const server = http.createServer(async (req, res) => {
    const reply = (status, data) => {
      res.writeHead(status, {
        "Content-Type": "application/json",
        "Cache-Control": "no-store",
      });
      res.end(JSON.stringify(data || {}));
    };
    const origin = req.headers.origin;
    if (origin && !allowed.includes(origin)) return reply(403);
    if (origin) res.setHeader("Access-Control-Allow-Origin", origin);
    res.setHeader("Vary", "Origin");
    res.setHeader(
      "Access-Control-Allow-Headers",
      "Content-Type, Authorization",
    );
    res.setHeader("Access-Control-Allow-Methods", "GET,PUT,OPTIONS");
    if (req.method === "OPTIONS") return reply(204);
    const account = req.url.match(/^\/vault\/([a-zA-Z0-9_-]{1,48})$/)?.[1];
    if (
      !account ||
      !Object.hasOwn(users, account) ||
      !timingSafeEqual(
        hash(req.headers.authorization || ""),
        hash("Bearer " + users[account]),
      )
    )
      return reply(401);
    const file = path.join(dir, hash(account).toString("hex") + ".json");
    const current = () =>
      fs.existsSync(file)
        ? JSON.parse(fs.readFileSync(file, "utf8"))
        : { rev: 0 };
    try {
      if (req.method === "GET") {
        const v = current();
        return v.rev ? reply(200, v) : reply(404);
      }
      if (req.method !== "PUT") return reply(405);
      let size = 0,
        data = [];
      for await (const buf of req) {
        size += buf.length;
        if (size > 4000000) return reply(413);
        data.push(buf);
      }
      const { box, rev } = JSON.parse(Buffer.concat(data).toString());
      if (
        !box ||
        box.version !== 1 ||
        !["cipher", "salt", "iv"].every(
          (k) =>
            typeof box[k] === "string" && /^[a-zA-Z0-9+/]+=*$/.test(box[k]),
        )
      )
        return reply(400);
      if (rev !== current().rev) return reply(409);
      const v = {
        rev: rev + 1,
        box: { version: 1, salt: box.salt, iv: box.iv, cipher: box.cipher },
      };
      fs.writeFileSync(file + ".new", JSON.stringify(v), { mode: 0o600 });
      fs.renameSync(file + ".new", file);
      reply(200, { rev: v.rev });
    } catch {
      reply(400);
    }
  });
  return server.listen(port, host);
}
module.exports = { start };
if (require.main === module)
  start({
    users: JSON.parse(process.env.DESK_USERS || "{}"),
    host: process.env.SYNC_BIND || "127.0.0.1",
    dir: process.env.SYNC_DIR || "./vaults",
    allowed: (process.env.DESK_ORIGINS || "http://127.0.0.1:8765").split(","),
  });
