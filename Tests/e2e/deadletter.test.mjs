// End-to-end tests: the built worker (Scripts/build.sh) under `wrangler dev`,
// which runs it in workerd with local R2, Durable Objects and email
// simulation. Run with `npm run test:e2e`.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { execFile, spawn } from "node:child_process";
import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { promisify } from "node:util";

// A third-party JMAP client for the interoperability test: the CLI of
// jmaplib (https://github.com/frappe/jmaplib, listed on jmap.io). CI installs
// a pinned version and sets JMAP_CLI; without it, that test is skipped.
const JMAP_CLI = process.env.JMAP_CLI;

const PORT = 8000 + Math.floor(Math.random() * 1000);
const BASE = `http://127.0.0.1:${PORT}`;
const ADMIN_TOKEN = "test-admin-token-0123456789";
const PASSWORD = "correct horse battery";
let wrangler;
let output = "";

before(async () => {
  const persist = mkdtempSync(join(tmpdir(), "deadletter-e2e-"));
  wrangler = spawn(
    "npx",
    ["wrangler", "dev", "--port", String(PORT), "--ip", "127.0.0.1", "--persist-to", persist,
     "--var", `ADMIN_TOKEN:${ADMIN_TOKEN}`, "--show-interactive-dev-session=false"],
    // Its own process group, so that `after` stops workerd along with wrangler.
    { stdio: ["ignore", "pipe", "pipe"], detached: true, env: { ...process.env, WRANGLER_SEND_METRICS: "false" } },
  );
  wrangler.stdout.on("data", (chunk) => { output += chunk; });
  wrangler.stderr.on("data", (chunk) => { output += chunk; });
  const deadline = Date.now() + 120_000;
  while (Date.now() < deadline) {
    try {
      const response = await fetch(`${BASE}/health`);
      if (response.ok) return;
    } catch {}
    await new Promise((resolve) => setTimeout(resolve, 500));
  }
  throw new Error(`wrangler dev did not start:\n${output}`);
});

after(() => {
  if (wrangler?.pid) {
    try {
      process.kill(-wrangler.pid, "SIGTERM");
    } catch {}
  }
  wrangler?.stdout.destroy();
  wrangler?.stderr.destroy();
});

const admin = { authorization: `Bearer ${ADMIN_TOKEN}`, "content-type": "application/json" };
const basic = (user, password) => ({ authorization: `Basic ${Buffer.from(`${user}:${password}`).toString("base64")}` });

async function adminCall(method, path, body) {
  const response = await fetch(`${BASE}/api/admin${path}`, { method, headers: admin, body: body && JSON.stringify(body) });
  const text = await response.text();
  return { status: response.status, body: text ? JSON.parse(text) : null };
}

async function jmap(auth, methodCalls) {
  const response = await fetch(`${BASE}/jmap/api`, {
    method: "POST",
    headers: { ...auth, "content-type": "application/json" },
    body: JSON.stringify({
      using: ["urn:ietf:params:jmap:core", "urn:ietf:params:jmap:mail", "urn:ietf:params:jmap:submission"],
      methodCalls,
    }),
  });
  assert.equal(response.status, 200, await response.clone().text());
  return (await response.json()).methodResponses;
}

async function sendInbound(from, to, raw) {
  const url = `${BASE}/cdn-cgi/handler/email?from=${encodeURIComponent(from)}&to=${encodeURIComponent(to)}`;
  return fetch(url, { method: "POST", body: raw });
}

const message = (subject, messageId) => [
  "From: Alice <alice@example.org>",
  "To: Jane <jane@example.com>",
  `Subject: ${subject}`,
  "Date: Sun, 29 Nov 2026 10:00:00 +0000",
  `Message-ID: <${messageId}>`,
  "Content-Type: text/plain; charset=utf-8",
  "",
  "Hello from the e2e test. Ünïcödé too.",
  "",
].join("\r\n");

let session;
const jane = basic("jane@example.com", PASSWORD);

test("admin API provisions a domain, an account and an alias", async () => {
  assert.equal((await fetch(`${BASE}/api/admin/domains`)).status, 401);
  assert.equal((await adminCall("POST", "/domains", { name: "example.com" })).status, 201);
  const weak = await adminCall("POST", "/accounts", { address: "weak@example.com", password: "short" });
  assert.equal(weak.status, 400);
  const created = await adminCall("POST", "/accounts", { address: "jane@example.com", password: PASSWORD, name: "Jane" });
  assert.equal(created.status, 201, JSON.stringify(created.body));
  assert.equal(created.body.address, "jane@example.com");
  assert.equal((await adminCall("POST", "/aliases", { address: "hello@example.com", target: "jane@example.com" })).status, 201);
  assert.deepEqual((await adminCall("GET", "/domains")).body, ["example.com"]);
});

test("JMAP session requires credentials and describes the account", async () => {
  const anonymous = await fetch(`${BASE}/.well-known/jmap`);
  assert.equal(anonymous.status, 401);
  assert.match(anonymous.headers.get("www-authenticate"), /Basic/);
  assert.equal((await fetch(`${BASE}/.well-known/jmap`, { headers: basic("jane@example.com", "wrong password!") })).status, 401);

  const response = await fetch(`${BASE}/.well-known/jmap`, { headers: jane });
  assert.equal(response.status, 200);
  assert.equal(response.headers.get("access-control-allow-origin"), "*");
  session = await response.json();
  assert.equal(session.username, "jane@example.com");
  assert.ok(session.capabilities["urn:ietf:params:jmap:mail"]);
  assert.equal(session.apiUrl, `${BASE}/jmap/api`);
});

test("inbound mail is delivered, including to aliases and subaddresses", async () => {
  assert.ok((await sendInbound("alice@example.org", "jane@example.com", message("First", "m1@example.org"))).ok);
  assert.ok((await sendInbound("alice@example.org", "hello@example.com", message("Via alias", "m2@example.org"))).ok);
  assert.ok((await sendInbound("alice@example.org", "jane+lists@example.com", message("Subaddress", "m3@example.org"))).ok);
  await sendInbound("alice@example.org", "nobody@example.com", message("Bounce", "m4@example.org"));
  assert.match(output, /rejected mail from alice@example.org to unknown recipient nobody@example.com/);

  const accountId = session.primaryAccounts["urn:ietf:params:jmap:mail"];
  const responses = await jmap(jane, [
    ["Mailbox/query", { accountId, filter: { role: "inbox" } }, "m"],
    ["Email/query", { accountId, sort: [{ property: "receivedAt", isAscending: true }] }, "q"],
    ["Email/get", { accountId, "#ids": { resultOf: "q", name: "Email/query", path: "/ids" },
      properties: ["subject", "from", "preview", "bodyValues", "textBody"], fetchTextBodyValues: true }, "g"],
  ]);
  const emails = responses[2][1].list;
  assert.deepEqual(emails.map((email) => email.subject), ["First", "Via alias", "Subaddress"]);
  assert.equal(emails[0].from[0].email, "alice@example.org");
  const part = emails[0].textBody[0].partId;
  assert.match(emails[0].bodyValues[part].value, /Ünïcödé/);
});

test("uploads and downloads blobs", async () => {
  const accountId = session.primaryAccounts["urn:ietf:params:jmap:mail"];
  const upload = await fetch(`${BASE}/jmap/upload/${accountId}/`, {
    method: "POST", headers: { ...jane, "content-type": "text/plain" }, body: "attachment body",
  });
  assert.equal(upload.status, 201);
  const { blobId, size } = await upload.json();
  assert.equal(size, 15);
  const download = await fetch(`${BASE}/jmap/download/${accountId}/${blobId}/notes.txt?type=text/plain`, { headers: jane });
  assert.equal(download.status, 200);
  assert.equal(await download.text(), "attachment body");
  assert.match(download.headers.get("content-disposition"), /notes\.txt/);
  assert.equal((await fetch(`${BASE}/jmap/download/someone-else/${blobId}/x`, { headers: jane })).status, 404);
});

test("drafts are sent through the send_email binding and filed in Sent", async () => {
  const accountId = session.primaryAccounts["urn:ietf:params:jmap:mail"];
  const [[, mailboxes], [, identities]] = await jmap(jane, [
    ["Mailbox/get", { accountId, ids: null, properties: ["role"] }, "m"],
    ["Identity/get", { accountId }, "i"],
  ]);
  const role = (name) => mailboxes.list.find((mailbox) => mailbox.role === name).id;
  const responses = await jmap(jane, [
    ["Email/set", { accountId, create: { d: {
      mailboxIds: { [role("drafts")]: true }, keywords: { $draft: true, $seen: true },
      from: [{ name: "Jane", email: "jane@example.com" }], to: [{ email: "bob@example.net" }],
      subject: "Hello Bob", bodyValues: { t: { value: "Sent from deadletter." } }, textBody: [{ partId: "t", type: "text/plain" }],
    } } }, "e"],
    ["EmailSubmission/set", { accountId,
      create: { s: { identityId: identities.list[0].id, emailId: "#d" } },
      onSuccessUpdateEmail: { "#s": { [`mailboxIds/${role("drafts")}`]: null, [`mailboxIds/${role("sent")}`]: true, "keywords/$draft": null } },
    }, "s"],
  ]);
  assert.ok(responses[1][1].created?.s, JSON.stringify(responses[1][1]));
  assert.equal(responses[2][0], "Email/set");
  const [[, sent]] = await jmap(jane, [["Email/query", { accountId, filter: { inMailbox: role("sent") } }, "q"]]);
  assert.equal(sent.ids.length, 1);
});

test("API tokens authenticate as bearer credentials", async () => {
  const response = await fetch(`${BASE}/auth/token`, {
    method: "POST", headers: { ...jane, "content-type": "application/json" }, body: JSON.stringify({ label: "e2e" }),
  });
  assert.equal(response.status, 201);
  const { token } = await response.json();
  assert.match(token, /^dl_/);
  const sessionResponse = await fetch(`${BASE}/jmap/session`, { headers: { authorization: `Bearer ${token}` } });
  assert.equal(sessionResponse.status, 200);
  assert.equal((await fetch(`${BASE}/auth/token`, { method: "DELETE", headers: { authorization: `Bearer ${token}` } })).status, 204);
  assert.equal((await fetch(`${BASE}/jmap/session`, { headers: { authorization: `Bearer ${token}` } })).status, 401);
});

test("web pages: sign in, account settings and admin", async () => {
  const signIn = await fetch(`${BASE}/`);
  assert.equal(signIn.status, 200);
  assert.match(await signIn.text(), /<form method="post" action="\/login"/);

  const crossSite = await fetch(`${BASE}/login`, {
    method: "POST", headers: { origin: "https://evil.example", "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ address: "jane@example.com", password: PASSWORD }), redirect: "manual",
  });
  assert.equal(crossSite.status, 403);

  const login = await fetch(`${BASE}/login`, {
    method: "POST", headers: { origin: BASE, "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ address: "jane@example.com", password: PASSWORD }), redirect: "manual",
  });
  assert.equal(login.status, 303);
  const cookie = login.headers.get("set-cookie").split(";")[0];
  const account = await fetch(`${BASE}/`, { headers: { cookie } });
  const html = await account.text();
  assert.match(html, /Jane · jane@example\.com/);
  assert.match(html, /\/\.well-known\/jmap/);
  // The session cookie is not a JMAP credential.
  assert.equal((await fetch(`${BASE}/jmap/session`, { headers: { cookie } })).status, 401);

  const adminLogin = await fetch(`${BASE}/admin/login`, {
    method: "POST", headers: { origin: BASE, "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ token: ADMIN_TOKEN }), redirect: "manual",
  });
  assert.equal(adminLogin.status, 303);
  const adminCookie = adminLogin.headers.get("set-cookie").split(";")[0];
  const adminPage = await (await fetch(`${BASE}/admin`, { headers: { cookie: adminCookie } })).text();
  assert.match(adminPage, /hello@example\.com/);
});

test("a third-party JMAP client (jmaplib's CLI) can read, file and send mail", { skip: !JMAP_CLI && "set JMAP_CLI to jmaplib's jmap command" }, async () => {
  // A fresh account, so this test doesn't depend on the others' leftovers.
  const user = "carol@example.com";
  assert.equal((await adminCall("POST", "/accounts", { address: user, password: PASSWORD, name: "Carol" })).status, 201);
  assert.ok((await sendInbound("alice@example.org", user, message("Interop hello", "interop@example.org"))).ok);

  // Its own HOME, so the CLI's config, keyring and listing cache start empty.
  const home = mkdtempSync(join(tmpdir(), "deadletter-jmaplib-"));
  const env = {
    ...process.env, HOME: home, XDG_CONFIG_HOME: join(home, ".config"), XDG_CACHE_HOME: join(home, ".cache"),
    JMAP_URL: `${BASE}/.well-known/jmap`, JMAP_USER: user, JMAP_PASSWORD: PASSWORD, NO_COLOR: "1", COLUMNS: "200",
  };
  const run = promisify(execFile);
  const jmap = async (...args) => {
    try {
      return (await run(JMAP_CLI, ["--no-keyring", "--quiet", "--yes", ...args], { env, timeout: 60_000 })).stdout;
    } catch (error) {
      throw new Error(`jmap ${args.join(" ")} failed (${error.code}):\n${error.stdout}\n${error.stderr}`);
    }
  };

  assert.match(await jmap("server", "echo"), /"ping": "jmap"/);
  const conformance = await jmap("server", "conformance");
  for (const urn of ["core", "mail", "submission", "vacationresponse"]) {
    assert.match(conformance, new RegExp(`urn:ietf:params:jmap:${urn}\\tsupported`), conformance);
  }

  assert.match(await jmap("mailbox", "list"), /^Inbox\tinbox\t1\t1\t/m);
  assert.match(await jmap("mail", "list"), /^1\tN\t.*\tAlice\tInterop hello\t/m);
  assert.match(await jmap("mail", "read", "1"), /Subject: Interop hello[\s\S]*Hello from the e2e test/);
  assert.match(await jmap("mail", "search", "Interop"), /Interop hello/);

  // Keywords and moves: flagged and read, then archived out of the Inbox.
  await jmap("mail", "flag", "1");
  await jmap("mail", "seen", "1");
  assert.match(await jmap("mail", "list"), /^1\t\*\t.*Interop hello/m);
  await jmap("mail", "archive", "1");
  assert.doesNotMatch(await jmap("mail", "list"), /Interop hello/);
  assert.match(await jmap("mail", "list", "--in", "Archive"), /Interop hello/);

  // Sending: an upload, Email/set and EmailSubmission/set, filed in Sent.
  const attachment = join(home, "notes.txt");
  writeFileSync(attachment, "interop notes\n");
  await jmap("send", "--to", "bob@example.net", "--subject", "Interop send", "--body", "Sent by jmaplib.", "--attach", attachment);
  assert.match(await jmap("mail", "list", "--in", "Sent"), /bob@example\.net\tInterop send/);
  assert.match(await jmap("mail", "read", "1"), /Sent by jmaplib\.[\s\S]*notes\.txt \(text\/plain/);

  // Importing a message file, and deleting to Trash and then for good.
  const eml = join(home, "imported.eml");
  writeFileSync(eml, "From: Dave <dave@example.org>\r\nTo: carol@example.com\r\nSubject: Imported by jmaplib\r\nMessage-ID: <imp@example.org>\r\n\r\nImported.\r\n");
  await jmap("mail", "import", eml);
  assert.match(await jmap("mail", "list"), /^1\t.*Imported by jmaplib/m);
  await jmap("mail", "delete", "1");
  assert.match(await jmap("mail", "list", "--in", "Trash"), /Imported by jmaplib/);
  await jmap("mail", "delete", "--permanent", "1");
  assert.doesNotMatch(await jmap("mail", "list", "--in", "Trash"), /Imported by jmaplib/);

  await jmap("mailbox", "create", "Projects");
  assert.match(await jmap("mailbox", "list"), /^Projects\t\t0\t0\t/m);

  await jmap("vacation", "set", "--subject", "Away", "--body", "Back Monday");
  await jmap("vacation", "enable");
  assert.match(await jmap("vacation", "show"), /enabled\tyes[\s\S]*subject\tAway/);
});

test("deleting an account removes its mail and credentials", async () => {
  assert.equal((await adminCall("DELETE", "/accounts/jane@example.com")).status, 204);
  assert.equal((await fetch(`${BASE}/jmap/session`, { headers: jane })).status, 401);
  const remaining = (await adminCall("GET", "/accounts")).body.map((account) => account.address);
  assert.ok(!remaining.includes("jane@example.com"), remaining.join(", "));
});
