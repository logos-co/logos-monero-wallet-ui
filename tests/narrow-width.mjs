// At a phone's width nothing on the Wallets screen or in its sheets reaches past the view's right
// edge, or past the bordered or clipping box it sits in, and every sheet is a bottom sheet; widened
// again, the sheets are dialogs. Every test file shares one window size, so this narrows the view
// itself. The open-wallet screens need a wallet, which a test profile has none of: ci/states.qml
// checks them, at the same width, against a fake backend. Run with `nix run .#ui-tests`.
import { resolve } from "node:path";

const root = process.env.LOGOS_QT_MCP || new URL("../result-mcp", import.meta.url).pathname;
const { test, run } = await import(resolve(root, "test-framework/framework.mjs"));

// What the app gets in a 390 px window beside Basecamp's sidebar.
const PHONE = 290;
const SHEETS = ["addWalletSheet", "createSheet", "seedSheet", "keysSheet", "openWalletSheet", "nodeSheet"];

// Evaluated in the context of the object, so the view's ids resolve.
async function evalOn(app, objectName, expression) {
  const match = ((await app.findByProperty("objectName", objectName)).matches ?? [])[0];
  if (!match) throw new Error(`no ${objectName}`);
  const res = await app.inspector.send("evaluate", { objectId: match.id, expression });
  if (res.error) throw new Error(res.error);
  return res.result;
}
const view = (app, expression) => evalOn(app, "moneroWalletRoot", expression);

// The outermost visible items under `top` whose right edge passes the view's, or the right edge of
// a clipping or bordered box they sit in, and the texts that paint past their own box, neither
// wrapped, elided nor clipped. A sideways scroller's content is its own, a scroll bar is drawn over
// the content, and a tab bar places its own tabs.
const pastTheEdge = (top) => `(function () {
  var out = [];
  function name(it) { return (it.objectName ? it.objectName + " " : "") + String(it).replace(/\\(0x.*$/, "").replace(/_QMLTYPE_\\d+/, ""); }
  function walk(it, limit, box) {
    if (!it || !it.visible || it.width <= 0 || it.opacity === 0) return;
    if (String(it).indexOf("QQuickItem(") === 0 && it.children.length === 0) return;
    var right = it.mapToItem(root, 0, 0).x + it.width;
    if (right > limit + 1) { out.push(name(it) + " to " + Math.round(right) + " past " + box + " at " + Math.round(limit)); return; }
    if (String(it).indexOf("ScrollBar") >= 0 || (it.flickableDirection !== undefined && it.flickableDirection === 1)) return;
    if (String(it).indexOf("LogosTabBar") === 0) return;
    if (it.elide !== undefined && it.cursorPosition === undefined && it.text !== "" && !it.clip
        && it.elide === Text.ElideNone && it.contentWidth > it.width + 1) {
      out.push(name(it) + " '" + String(it.text).slice(0, 40) + "' paints " + Math.round(it.contentWidth) + " in " + Math.round(it.width)); return;
    }
    var bounded = it.clip === true || (it.border !== undefined && it.border.width > 0);
    for (var i = 0; i < it.children.length; i++)
      walk(it.children[i], bounded ? Math.min(limit, right) : limit, bounded ? name(it) : box);
  }
  walk(${top}, root.width, "the view");
  return JSON.stringify(out);
})()`;

// Laid out again after a change, then nothing past the edge.
async function nothingPastTheEdge(app, what, top = "root") {
  let past = [];
  await app.waitFor(async () => {
    past = JSON.parse(await view(app, pastTheEdge(top)));
    if (past.length) throw new Error(past.join(", "));
  }, { timeout: 5000, interval: 250, description: `${what} inside the view` });
}

async function narrow(app, width) {
  await view(app, width ? `root.anchors.fill = undefined; root.width = ${width}` : "root.anchors.fill = root.parent");
}

test("narrow width: the Wallets screen is up", async (app) => {
  await app.waitFor(async () => {
    if (await view(app, "root.ready") !== true || await evalOn(app, "walletsPage", "visible") !== true)
      throw new Error("not yet");
  }, { timeout: 60000, interval: 500, description: "the Wallets screen" });
});

test("narrow width: beside a wide page the sheets are dialogs", async (app) => {
  if (await view(app, "root.width") < 840) throw new Error("the test window is not a desktop's");
  for (const sheet of SHEETS) {
    await view(app, `${sheet}.open()`);
    await app.waitFor(async () => {
      if (await view(app, `${sheet}.visible && !${sheet}.sheet`) !== true) throw new Error(`${sheet} is a sheet`);
    }, { timeout: 5000, interval: 100, description: `${sheet} as a dialog` });
    await view(app, `${sheet}.close()`);
  }
});

// The network picker is a design-system select: a dropdown beside a wide page, a sheet across the
// bottom of a phone-wide window. A select measures its window's overlay, so that is what is narrowed.
test("narrow width: in a phone-wide window the network picker is a sheet", async (app) => {
  await view(app, "nodeSheet.open()");
  const full = await evalOn(app, "networkPicker", "Overlay.overlay.width");
  await evalOn(app, "networkPicker", "Overlay.overlay.width = 360");
  try {
    await evalOn(app, "networkPicker", "popup.open()");
    await app.waitFor(async () => {
      if (await evalOn(app, "networkPicker", "popup.visible && sheet") !== true) throw new Error("not a sheet");
    }, { timeout: 5000, interval: 100, description: "the network picker as a sheet" });
  } finally {
    await evalOn(app, "networkPicker", `popup.close(); Overlay.overlay.width = ${full}`);
    await view(app, "nodeSheet.close()");
  }
});

test("narrow width: at a phone's width the Wallets screen fits, before and after Node is set up", async (app) => {
  await narrow(app, PHONE);
  // A fresh profile has not saved Node for this network: the first-run choice is on the screen.
  await nothingPastTheEdge(app, "the Wallets screen with its first-run choice");
  const answered = await view(app, "root.torUseAnswered");
  await view(app, "root.torUseAnswered = true");
  try {
    await nothingPastTheEdge(app, "the Wallets screen");
  } finally {
    await view(app, `root.torUseAnswered = ${answered}`);
  }
});

test("narrow width: at a phone's width every sheet is a bottom sheet, and fits", async (app) => {
  for (const sheet of SHEETS) {
    await view(app, `${sheet}.open()`);
    await app.waitFor(async () => {
      if (await view(app, `${sheet}.visible && ${sheet}.sheet`) !== true) throw new Error(`${sheet} is not a sheet`);
    }, { timeout: 5000, interval: 100, description: `${sheet} as a sheet` });
    await nothingPastTheEdge(app, sheet, `${sheet}.contentItem.parent`);
    await view(app, `${sheet}.close()`);
  }
  // Your own node at an address, through Tor: the deepest branch of the Node sheet.
  await view(app, `nodeSheet.open(); root.chooseNodeSource("own", "address"); ndOwnAddr.text = "http://my-own-monero-node.example.org:18081"`);
  try {
    await nothingPastTheEdge(app, "the Node sheet, your own node at an address", "nodeSheet.contentItem.parent");
  } finally {
    await view(app, "nodeSheet.close()");
  }
});

test("narrow width: widened again, the sheets are dialogs", async (app) => {
  await narrow(app, 0);
  await view(app, "nodeSheet.open()");
  await app.waitFor(async () => {
    if (await view(app, "nodeSheet.visible && !nodeSheet.sheet") !== true) throw new Error("still a sheet");
  }, { timeout: 5000, interval: 100, description: "the Node sheet as a dialog" });
  await view(app, "nodeSheet.close()");
});

run();
