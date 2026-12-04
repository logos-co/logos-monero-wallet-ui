// intents_module delivers this app's four intents to its backend, monero_wallet_ui_backend. The
// fixture app monero_intent_probe (tests/fixtures/intent-probe) asks for each from its own
// backend; the chooser offers the Monero wallet, it is picked, and the probe reads the answer.
// ui-tests open the probe beside this app with --intents-attention immediate (see flake.nix), so
// a request opens without a click. Nothing here needs a wallet or a node. Run with
// `nix run .#ui-tests`.
import { readdirSync, readFileSync } from "node:fs";
import { join, resolve } from "node:path";

const root = process.env.LOGOS_QT_MCP || new URL("../result-mcp", import.meta.url).pathname;
const { test, run } = await import(resolve(root, "test-framework/framework.mjs"));

const APP = "monero_wallet_ui";
const PAY_TO = "5" + "A".repeat(94);

function sessionLog() {
  const logs = join(process.env.BASECAMP_TEST_USER_DIR, "logs");
  const file = readdirSync(logs).filter((f) => /^basecamp_.*\.log$/.test(f)).sort().pop();
  if (!file) throw new Error(`no session log in ${logs}`);
  return readFileSync(join(logs, file), "utf8");
}

// Evaluated in the context of the object, so the ids of its file resolve.
async function evalOn(app, objectName, expression) {
  const match = ((await app.findByProperty("objectName", objectName)).matches ?? [])[0];
  if (!match) throw new Error(`no ${objectName}`);
  const res = await app.inspector.send("evaluate", { objectId: match.id, expression });
  if (res.error) throw new Error(res.error);
  return res.result;
}
const probe = (app, expression) => evalOn(app, "probe.root", expression);
const wallet = (app, expression) => evalOn(app, "moneroWalletRoot", expression);

// The probe asks; the chooser offers the Monero wallet, and it is picked.
async function ask(app, intent, params) {
  await probe(app, `backend.ask(${JSON.stringify(intent)}, ${JSON.stringify(JSON.stringify(params))})`);
  // From the chooser's Open button: an item inside its file, where the file's ids resolve.
  await app.waitFor(async () => {
    const shown = await evalOn(app, "intentChooserConfirm",
      `JSON.stringify({ visible: root.visible, intent: d.intentName, offered: d.providers.map(function (p) { return p.moduleName }) })`);
    const s = JSON.parse(shown);
    if (!s.visible || s.intent !== intent || !s.offered.includes(APP))
      throw new Error(`${shown}; the probe: ${await probe(app, "backend.outcome")}`);
  }, { timeout: 20000, interval: 250, description: `the chooser for ${intent} offering the Monero wallet` });
  await evalOn(app, "intentChooserConfirm", `d.answer("${APP}")`);
}

// The probe's answer, once it has one.
async function answer(app, intent) {
  let outcome = "";
  await app.waitFor(async () => {
    outcome = await probe(app, "backend.outcome");
    if (outcome === "asking" || outcome === "waiting") throw new Error(outcome);
  }, { timeout: 20000, interval: 250, description: `the answer to ${intent}` });
  return outcome;
}

test("intents: the wallet and the probe are up", async (app) => {
  await app.waitFor(async () => {
    if (await wallet(app, "root.ready") !== true) throw new Error("the wallet");
    if (await probe(app, "ready") !== true) throw new Error("the probe");
  }, { timeout: 60000, interval: 500, description: "both views and their backends" });
});

test("intents: monero.accounts.manage is answered by the wallet's backend", async (app) => {
  await ask(app, "monero.accounts.manage", {});
  const outcome = await answer(app, "monero.accounts.manage");
  if (outcome !== "ok") throw new Error(`the probe got ${outcome}`);
  if (!sessionLog().includes(`${APP}: monero.accounts.manage for`))
    throw new Error("the backend did not say it took monero.accounts.manage");
});

test("intents: monero.wallet.unlock naming no wallet is a bad request", async (app) => {
  await ask(app, "monero.wallet.unlock", { wallet: "" });
  const outcome = await answer(app, "monero.wallet.unlock");
  if (outcome !== "error: bad_request") throw new Error(`the probe got ${outcome}`);
  if (!/monero\.wallet\.unlock for monero_intent_probe\S* names no wallet/.test(sessionLog()))
    throw new Error("the backend did not say why it refused");
  if (await wallet(app, "root.unlockPending") !== false) throw new Error("the view shows an unlock waiting");
});

test("intents: monero.wallet.unlock waits on screen, and closing the sheet answers cancelled", async (app) => {
  await ask(app, "monero.wallet.unlock", { wallet: "asked-for" });
  await app.waitFor(async () => {
    const s = JSON.parse(await wallet(app,
      `JSON.stringify({ backend: root.backend.unlockWallet, pending: root.unlockPending, open: openWalletSheet.opened, name: root.openTarget })`));
    if (s.backend !== "asked-for" || !s.pending || !s.open || s.name !== "asked-for") throw new Error(JSON.stringify(s));
  }, { timeout: 20000, interval: 250, description: "the backend to hold the unlock, and the open sheet to show it" });
  if (await evalOn(app, "unlockAskedLine", "visible") !== true) throw new Error("no line saying another app asked");
  if (await probe(app, "backend.outcome") !== "waiting") throw new Error("answered before the person decided");
  // A close for a request the sheet no longer shows leaves this one waiting.
  await wallet(app, 'root.backend.dismissUnlock("an-earlier-request")');
  await new Promise((r) => setTimeout(r, 1500));
  if (await probe(app, "backend.outcome") !== "waiting") throw new Error("a close for another request answered this one");
  await wallet(app, "openWalletSheet.close()");
  const outcome = await answer(app, "monero.wallet.unlock");
  if (outcome !== "error: cancelled") throw new Error(`the probe got ${outcome}`);
  await app.waitFor(async () => {
    if (await wallet(app, "root.unlockPending") !== false) throw new Error("still pending");
  }, { timeout: 10000, interval: 250, description: "the view to forget the unlock" });
});

test("intents: monero.wallet.send with an amount as a number is a bad request", async (app) => {
  await ask(app, "monero.wallet.send", { address: PAY_TO, amount: 0.5 });
  const outcome = await answer(app, "monero.wallet.send");
  if (outcome !== "error: bad_request") throw new Error(`the probe got ${outcome}`);
});

test("intents: monero.wallet.send is held for the Send tab until a wallet opens", async (app) => {
  await ask(app, "monero.wallet.send", { address: PAY_TO, amount: "0.5" });
  const outcome = await answer(app, "monero.wallet.send");
  if (outcome !== "ok") throw new Error(`the probe got ${outcome}`);
  await app.waitFor(async () => {
    const s = JSON.parse(await wallet(app,
      `JSON.stringify({ fill: root.pendingSend, left: root.backend.sendFillJson })`));
    if (!s.fill || s.fill.address !== PAY_TO || s.fill.amount !== "0.5" || !/^monero_intent_probe/.test(s.fill.by) || s.left !== "")
      throw new Error(JSON.stringify(s));
  }, { timeout: 10000, interval: 250, description: "the view to hold the fill, taken off the backend" });
  await wallet(app, "root.pendingSend = null");
});

// intents_module passes cancelled, bad_request and failed on, and nothing else: the backend logs why.
test("intents: monero.wallet.review_send with no wallet open is refused, and the log says why", async (app) => {
  await ask(app, "monero.wallet.review_send", { requestId: "s1" });
  const outcome = await answer(app, "monero.wallet.review_send");
  if (outcome !== "error: failed") throw new Error(`the probe got ${outcome}`);
  if (!sessionLog().includes(`${APP}: answered failed: no wallet open`))
    throw new Error("the backend did not log why it refused");
});

run();
