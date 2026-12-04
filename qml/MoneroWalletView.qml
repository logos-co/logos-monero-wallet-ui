import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import Logos.Controls
import Logos.Icons
import Logos.Theme

// The Monero wallet: one app, as every Monero wallet is one app. With nothing open it shows the
// Wallets screen (open · create · restore); with a wallet open it shows balances, send, receive
// and activity, and keeps close / change password / show seed under Settings, where Monero GUI
// keeps them.
//
// It takes the wallet password — as a SLOT argument only — and shows a seed as a SLOT return
// value only. Never a PROP: a PROP is cached in the replica and broadcast to every connected one.
//
// Every string this view did not author is rendered PlainText: LogosText is AutoText, and a
// wallet name is user input. EMPTY JSON means "not read yet" → em-dash.
Item {
    id: root
    objectName: "moneroWalletRoot"
    anchors.fill: parent

    Rectangle { anchors.fill: parent; color: Theme.palette.background }

    readonly property var backend: logos.module("monero_wallet_ui")
    property bool ready: false

    // A wallet another app asked us to open, answered once the open job settles. The NAME is
    // kept too: the user can reach the wallet list and open a different wallet in one click, and
    // answering ok for that one would tell the requester it has wallet A when it has wallet B.
    property string unlockRequestId: ""
    property string unlockWallet: ""
    // The wallet a card or another app named; "" when the Open dialog asks for a name too.
    property string openTarget: ""
    // Forget a wallet (ADR-0015): offered only once the backend has forgetWallet (logos-monero-wallet-backend
    // and -core-module, filed); until then the button and its warning stay out of sight.
    readonly property bool canForget: ready && backend !== null && typeof backend.forgetWallet === "function"
    property string forgetTarget: ""
    function openWalletNamed(name) { root.openTarget = name; openNameField.text = name; openWalletSheet.open() }
    // A send another app asked us to fill in (monero.wallet.send): { address, amount, by, at }. It
    // goes into the Send tab as if typed, for the person to review and send here; the request
    // itself sends nothing. Held until a wallet is open when none is yet, but only for
    // pendingSendTtlMs and only on the network it arrived on: a fill that turns up long after the
    // request, or on another network, is one the person no longer connects with who asked.
    property var pendingSend: null
    readonly property int pendingSendTtlMs: 10 * 60 * 1000
    // Who filled the Send fields, and with what. The "Filled in by" line shows while the fields
    // still hold exactly that, so typing over either takes the attribution away with it.
    property string filledBy: ""
    property string filledAddress: ""
    property string filledAmount: ""
    readonly property bool showFilledBy: filledBy !== "" && sendAddr.text === filledAddress && sendAmt.text === filledAmount
    property string shownSecret: ""
    property string secretKind: ""
    // Receive-tab selection and the inline label editor.
    property int labelIndex: -1
    property string labelDraft: ""
    // Which transaction row is expanded, by txid (an index would follow the wrong row when
    // the list re-sorts under a new confirmation).
    property string openTx: ""
    property bool clearNodePassword: false
    // A send another app prepared and asked us to review (monero.wallet.review_send).
    // reviewIntentId: the intent to answer once the send settles; set as soon as the request is
    //   accepted, before the backend has adopted it, so a second request meanwhile is busy.
    // reviewSendId: the backend requestId adopted into the sheet. Kept until the sheet is
    //   dismissed, so the sheet stays attributed (and the form stays hidden) after the answer.
    // reviewRequester: who raised the intent. The backend records who called prepare_send
    //   (send.requester) and reviewSend refuses a hand-over from anyone else, so on a current
    //   backend the two are the same module. An older backend records none, and the sheet then
    //   says only who handed it over.
    property string reviewIntentId: ""
    property string reviewSendId: ""
    property string reviewRequester: ""
    property string reviewLastState: ""
    // The same four intents through intents_module: the backend answers them and holds what waits
    // for the person here. An unlock to show, a send to fill in, a handed-over send on the sheet.
    readonly property string backendUnlock: ready ? (backend.unlockWallet || "") : ""
    readonly property string backendFill: ready ? (backend.sendFillJson || "") : ""
    readonly property var backendReview: ready ? j(backend.reviewJson, "{}") : ({})
    readonly property bool unlockPending: unlockRequestId !== "" || backendUnlock !== ""
    // The intents_module request the open sheet shows, handed back when it closes without an open.
    property string backendUnlockRequest: ""

    // ---- "Use Tor for": the node module's all, identifying or none, saved per network in Node before any wallet ----
    // Most private first; identifying stays the default.
    readonly property var torUseModes: ["all", "identifying", "none"]
    readonly property var torUseInfo: ready ? j(backend.torUseJson, "{}") : ({})
    readonly property string torUse: torUseModes.indexOf(torUseInfo.torUse) >= 0 ? torUseInfo.torUse : ""
    // False only from a node module that keeps the choice and has not been given it yet.
    readonly property bool torUseUnchosen: torUseInfo.torUseChosen === false
    // Saved in Node: wallets open before the reads catch up. Each network asks anew.
    property bool torUseAnswered: false
    // The network the shown setting belongs to.
    readonly property string torUseNetwork: torUseInfo.network || activeNetwork
    // The node refuses a change while a wallet is open, opening or closing.
    readonly property bool torUseLocked: walletOpen || busy || status.state === "opening" || status.state === "closing"
    // Create, restore and open wait for Node to be saved; never while a wallet is open, opening or closing.
    readonly property bool nodeSetupNeeded: ready && torUseUnchosen && !torUseAnswered && !torUseLocked
    property bool torUseSending: false
    property string torUseNote: ""
    property string nodeSetupNote: ""
    // The Node sheet's words, shared with the Bitcoin and Zcash wallets.
    readonly property string torUseIntro: "Your own node is the most private. Public sources are run by other people."
    function torUseNetworkLine() { return "For " + (root.torUseNetwork || "this network") + ". Each network has its own setting." }
    readonly property string ownNodeSummary: "A Monero node, in Logos or at an address."
    readonly property string ownNodeNote: (localSends !== ""
        ? "<b>Benefits:</b> the wallet asks only your node for the chain, so no one else's node sees your wallet's requests.<br><br>"
          + "<b>Sending:</b> payments go as Sending payments says: through a public node over Tor, which sees them but not your "
          + "IP address, or through your node, which passes them to its peers from its own IP address (over Tor when the "
          + "Monero Node app sends over Tor).<br><br>"
        : "<b>Benefits:</b> the wallet asks only your node for the chain and sends only through it, so "
          + "no one else's node sees your wallet's requests or which outputs your sends spend. Your node "
          + "passes your sends on to its peers from its own IP address.<br><br>")
                                          + "<b>Costs:</b> on mainnet about 60 GB of disk pruned or 250 GB unpruned, a first sync that "
                                          + "takes hours to days, and the node must run while you use the wallet."
    readonly property string publicSummary: "Monero nodes run by other people."
    readonly property string torUseTorIntro: "Tor hides your IP address, which can reveal where you are, from public sources, but "
                                             + "it is slower than a direct connection."
    readonly property string torUseEveryMode: "In every mode, anything on your own network is reached directly, and an onion "
                                              + "address only through Tor. Use Tor for doesn't apply to your own node."
    readonly property var torUseCopy: ({
        identifying: {
            label: "Only what identifies you",
            happens: "Each time you open the wallet, it catches up from a regular Monero node directly. Once caught up, or if "
                     + "that node stalls, it switches to a node reachable only over Tor for everything else, sends included.",
            pros: "Catching up is much faster than over Tor. The node that sees your sends, and the outputs they spend, "
                  + "never sees your IP address, and is run by someone other than the catch-up node.",
            cons: "The catch-up node can see that your IP address uses a Monero wallet, when you open it, and the block it "
                  + "starts from. If it stops answering well, the other public nodes are tried directly too. Your internet "
                  + "provider can see that you use Monero, and when. You can send only once the wallet has moved to Tor."
        },
        all: {
            label: "Everything",
            happens: "Every connection goes through Tor, to a node reachable only over Tor.",
            pros: "No node learns your IP address, and your internet provider can't see that you use Monero.",
            cons: "The slowest choice. Catching up after weeks away, or restoring, can take hours, and it stops while Tor is down."
        },
        none: {
            label: "Nothing",
            happens: "Every connection is direct; addresses over Tor aren't used.",
            pros: "The fastest choice, and it works where Tor is blocked.",
            cons: "The node sees your IP address together with your sends and the outputs they spend. Your internet provider "
                  + "can see that you use Monero."
        }
    })
    // A node you choose: each mode dials your two addresses rather than public nodes.
    readonly property var torUseChosenHappens: ({
        identifying: "Each time you open the wallet, it catches up from your direct address. Once caught up, it switches to your "
                     + "address over Tor for everything else, sends included. Without one, it uses the direct address over Tor throughout.",
        all: "Every connection goes through Tor, to your address over Tor, or to the direct address over Tor without one.",
        none: "Every connection goes to the direct address, without Tor."
    })
    // `then(error)` gets "" once the node stored it.
    function setTorUse(mode, then) {
        root.torUseSending = true
        logos.watch(backend.setTorUse(mode),
                    function (e) { root.torUseSending = false; then(e || "") },
                    function () { root.torUseSending = false; then("The wallet backend did not answer.") })
    }
    // A network's first Save: the checked mode, so an existing routing is never weakened, then the
    // node on screen. The sheet closes once the mode is stored.
    function saveNodeSetup(mode) {
        root.nodeSetupNote = ""
        root.setTorUse(mode || (root.torUse !== "" ? root.torUse : "identifying"), function (e) {
            root.nodeSetupNote = e
            if (e !== "") return
            root.torUseAnswered = true
            backend.saveNodeConfig(JSON.stringify(root.nodeDraft()))
            root.nodeSavePending = true
            nodeSheet.close()
        })
    }
    // What the open wallet is talking to, under "Use Tor for".
    // Said only while it limits what the person can do; on Tor the network chip says it (ADR-0002).
    function routeLine() {
        if (status.route === "catch_up") return "Catching up directly. Sends wait until the wallet has moved to Tor."
        if (status.route === "waiting_for_tor") return "Waiting for Tor. Nothing is fetched or sent until it is ready."
        return ""
    }

    Connections {
        target: logos
        function onViewModuleReadyChanged(moduleName, isReady) {
            if (moduleName === "monero_wallet_ui") root.ready = isReady && root.backend !== null
        }
        // We PROVIDE four Monero capabilities. Another app (a receive-only till, a companion)
        // can ask this wallet to unlock, to bring wallet management up, to fill in a send, or to review
        // a send it prepared. The one we ask for is
        // monero.node.configure: the local node has its own app.
        function onIntentRequested(requestId, intent, params, requesterName) {
            if (intent === "monero.wallet.send") {
                // Strings only: String(null) is "null", which would pass as an address, and a
                // number has already lost the exact amount the requester meant.
                var to = params && typeof params.address === "string" ? params.address.trim() : ""
                var amt = params && typeof params.amount === "string" ? params.amount.trim() : ""
                // the Send form's own rule for an amount (at most 12 places), and more than zero
                if (to === "" || /\s/.test(to) || to.length > 256
                    || !/^[0-9]*\.?[0-9]{1,12}$/.test(amt) || !/[1-9]/.test(amt)) {
                    logos.respond(requestId, false, ({}), "bad_request"); return
                }
                if (root.walletOpen && root.viewOnly) { logos.respond(requestId, false, ({}), "view-only wallet"); return }
                // Never overwrite a send already on screen. Fields typed but not yet reviewed ARE
                // replaced: nothing was sent from them, and the person reviews the new ones.
                if (root.sendOpen) { logos.respond(requestId, false, ({}), "busy"); return }
                root.pendingSend = { address: to, amount: amt, by: String(requesterName || ""),
                                     at: Date.now(), network: root.activeNetwork }
                if (root.walletOpen) root.fillPendingSend()
                logos.respond(requestId, true, ({}), "")   // arriving IS the request; handoff keeps the user here
                return
            }
            if (intent === "monero.accounts.manage") {
                if (root.walletOpen) root.selectTab(4)  // Settings holds management once open
                logos.respond(requestId, true, ({}), "")   // arriving IS the request; handoff keeps the user here
                return
            }
            if (intent === "monero.wallet.review_send") {
                var id = params && typeof params.requestId === "string" ? params.requestId.trim() : ""
                if (id === "") { logos.respond(requestId, false, ({}), "bad_request"); return }
                if (!root.walletOpen) { logos.respond(requestId, false, ({}), "no wallet open"); return }
                if (root.reviewIntentId !== "" || root.sendOpen) { logos.respond(requestId, false, ({}), "busy"); return }
                // A replica slot answers asynchronously: what it returns here is a pending call,
                // which is always truthy, so the verdict is read through logos.watch.
                root.reviewIntentId = requestId
                var by = String(requesterName || "")
                logos.watch(backend.reviewSend(id, by), function (refusal) {
                    if (refusal !== "") {
                        root.reviewIntentId = ""
                        logos.respond(requestId, false, ({}), String(refusal || "unknown request"))
                        return
                    }
                    root.reviewSendId = id
                    root.reviewRequester = by
                    root.selectTab(1)
                    root.answerReview()   // it may have settled before this answer arrived
                }, function () {
                    root.reviewIntentId = ""
                    logos.respond(requestId, false, ({}), "the wallet backend did not answer")
                })
                return
            }
            if (intent !== "monero.wallet.unlock") return
            var w = params && params.wallet ? String(params.wallet) : ""
            if (w === "") { logos.respond(requestId, false, ({}), "bad_request"); return }
            if (root.walletOpen && root.status.wallet === w) { logos.respond(requestId, true, ({}), ""); return }
            if (root.walletOpen) { logos.respond(requestId, false, ({}), "another wallet is already open"); return }
            root.unlockRequestId = requestId
            root.unlockWallet = w
            root.openWalletNamed(w)
        }
    }
    Component.onCompleted: root.ready = root.backend !== null && logos.isViewModuleReady("monero_wallet_ui")
    Connections {
        target: root.ready ? root.backend : null
        function onUnlockRequested(wallet, request) { root.backendUnlockRequest = request; root.openWalletNamed(wallet) }
        function onAccountsManageRequested() { if (root.walletOpen) root.selectTab(4) }
        function onReviewRequested() { root.selectTab(1) }
    }
    // Also when the view comes up after the request arrived.
    onBackendUnlockChanged: {
        root.backendUnlockRequest = root.backendUnlock !== "" ? backend.unlockRequest : ""
        if (root.backendUnlock !== "" && !root.walletOpen) root.openWalletNamed(root.backendUnlock)
    }
    onBackendFillChanged: {
        var f = root.j(root.backendFill, "null")
        if (!f) return
        Qt.callLater(function () { backend.takeSendFill() })
        root.pendingSend = { address: String(f.address || ""), amount: String(f.amount || ""), by: String(f.by || ""),
                             at: Number(f.at || 0), network: String(f.network || "") }
        if (root.walletOpen) root.fillPendingSend()
    }

    function j(t, fb) { try { return JSON.parse(t && t.length ? t : fb) } catch (e) { return JSON.parse(fb) } }
    readonly property var status: ready ? j(backend.statusJson, "{}") : ({})
    readonly property var networks: ready ? j(backend.networksJson, "{}") : ({})
    readonly property var wallets: ready ? j(backend.walletsJson, "[]") : []
    readonly property var node: ready ? j(backend.nodeHealthJson, "{}") : ({})
    readonly property var lastJob: ready ? j(backend.lastJobJson, "{}") : ({})
    readonly property bool busy: ready && backend.busy === true
    readonly property bool balancesRead: ready && backend.balancesJson !== ""
    readonly property var balances: balancesRead ? j(backend.balancesJson, "{}") : ({})
    readonly property bool receiveRead: ready && backend.receiveJson !== ""
    readonly property var receive: receiveRead ? j(backend.receiveJson, "{}") : ({})
    readonly property bool historyRead: ready && backend.historyJson !== ""
    readonly property var history: historyRead ? (j(backend.historyJson, "{}").rows || []) : []
    readonly property var send: ready ? j(backend.sendStatusJson, "{}") : ({})
    readonly property bool sendOpen: ready && backend.sendRequestId !== ""
    // Only a live send can be cancelled — the backend refuses cancel on a settled one, so the
    // Done button dismisses instead. An empty state (the record went away under us) dismisses too.
    readonly property bool sendLive: sendOpen && (send.state === "preparing" || send.state === "previewed"
                                                  || send.state === "committing")
    readonly property bool walletOpen: status.state === "ready" || status.state === "syncing"
    // The payment on the confirm card, and whether it goes back to this wallet (ADR-0008).
    readonly property var sendPreview: send.preview || null
    readonly property bool sendToSelf: !!sendPreview && ownAddressIndex(sendPreview.destination) >= 0
    // `busy` means the engine held its wallet lock past the read deadline, so that status carries
    // the state machine and NOTHING about the chain — no `connected`, no heights (see
    // WalletRuntime::status). A transaction build holds it for ~15 s, so reading the ABSENCE of
    // `connected` as "disconnected" would raise a false alarm at exactly the moment the user is
    // reviewing a transaction, and pair it with a fabricated 0 / 0.
    readonly property bool engineBusy: ready && status.busy === true
    // The engine's OWN socket to the daemon — not the node module's separate health probe, which
    // is what the node chip shows. wallet2 keeps returning its last known daemon height after the
    // daemon goes away, so this is the difference between "your balance is current" and "this is
    // what we last heard", and the sync chip has to render that difference.
    readonly property bool engineConnected: ready && walletOpen && !engineBusy && status.connected === true
    // The engine reads the daemon's height only once synchronized, as mid catch-up that read
    // waits behind the batch; until then the node module's probe says where the chain is.
    // The node's route goes over Tor and Tor is still starting: the node module answers
    // reachable:false with a "waiting" reason, which is not a failure (ADR-0002).
    readonly property bool nodeWaitsForTor: node.reachable === false && node.route === "proxied"
                                            && /^(Tor has not started|waiting for Tor|the Tor SOCKS port)/.test(node.error || "")
    readonly property string torProgress: { var m = /(\d+)%/.exec(node.error || ""); return m && m[1] !== "0" ? m[1] + "%" : "" }
    // An open wallet drops its connection for a few seconds while it reconnects, e.g. moving from the
    // direct catch-up to Tor. That is not a failure: the chip says "Not connected" only once the
    // connection has been gone for connectGraceMs (ADR-0002).
    readonly property int connectGraceMs: 30000
    property bool connectGrace: true
    readonly property bool engineDisconnected: root.walletOpen && !root.engineBusy && !root.engineConnected
    onEngineDisconnectedChanged: { if (root.engineDisconnected) { root.connectGrace = true; connectGraceTimer.restart() } else connectGraceTimer.stop() }
    Timer { id: connectGraceTimer; interval: root.connectGraceMs; onTriggered: root.connectGrace = false }
    readonly property int chainHeight: status.daemonHeight || (node.reachable === true ? node.height || 0 : 0)
    readonly property int syncPct: status.syncPercent !== undefined ? status.syncPercent
        : (chainHeight > 0 ? Math.floor(Math.min(status.walletHeight || 0, chainHeight) * 100 / chainHeight) : 0)
    readonly property bool viewOnly: !!status.watchOnly
    readonly property var nodeCfg: ready ? j(backend.nodeConfigJson, "{}") : ({})
    readonly property var localNode: ready ? j(backend.localNodeJson, "{}") : ({})
    // The mode the node form holds. Local is offered when monerod_module can serve this network,
    // or when it is already stored, so a user whose node module went away can switch back.
    readonly property string ndMode: ndSource === "own" && ndOwnKind === "logos" ? "local" : "remote"
    readonly property bool localOffered: localNode.available === true || nodeCfg.mode === "local"
    property string nodeIntentNote: ""
    // The node form edits ONE network's config, and the network picker sits on the same screen.
    // `nodeFormNetwork` records which network the fields currently hold, so a switch cannot save
    // one network's daemon over another's: the form repopulates when the new config arrives, and
    // Save is refused until it has.
    readonly property string activeNetwork: ready ? (networks.active || "") : ""
    readonly property string displayedNetwork: status.wallet ? (status.network || status.activeNetwork || "") : activeNetwork
    readonly property var walletsOnNetwork: wallets.filter(function(wallet) {
        return !wallet.network || wallet.network === root.activeNetwork
    })
    // The network the fields actually hold, taken from the CONFIG rather than from whatever is
    // active now: on a switch the new config arrives a poll later, and claiming the new network
    // while still showing the old one's daemon is the mis-save this exists to prevent.
    property string nodeFormNetwork: ""
    // A save was sent and we are waiting to see it in the stored config. Only a write that landed
    // changes nodeCfg, so this is what tells a successful save from a refused one.
    property bool nodeSavePending: false
    // The node sheet's draft, as its radios show it: where the chain comes from, then the choice under it.
    property string ndSource: "public"          // own | public
    property string ndOwnKind: "logos"          // logos (In Logos) | address
    property string ndPublicKind: "picked"      // picked | chosen
    property bool ndOwnTor: true                // Reach it through Tor, for your node on the internet
    property string ndWhichTor: "tor"           // tor (comes with Logos) | own
    property string ndProxyText: ""
    readonly property string ndOwnAddressKind: root.addressKind(ndOwnAddr.text)
    // Which Tor shows only where Tor is used: your own node by its address, public sources unless Nothing.
    readonly property bool ndUsesTor: ndSource === "own"
        ? ndOwnKind === "address" && (ndOwnAddressKind === "onion" || (ndOwnAddressKind === "internet" && ndOwnTor))
        : torUse !== "none"
    // Where the stored record gets the chain.
    readonly property string storedSource: nodeCfg.mode === "local" ? "own-logos" : nodeCfg.own === true ? "own-address"
        : (nodeCfg.source === "default" || !nodeCfg.url) ? "public-picked" : "public-chosen"
    // With your own node stored, where payments go: the node module's `sends`, absent from an older one.
    readonly property var sends: node.sends || torUseInfo.sends || ({})
    readonly property string localSends: typeof sends.localSends === "string" ? sends.localSends : ""
    readonly property string sendsRecommended: sends.localSendsRecommended || "servers"
    readonly property var sendNode: sends.sendNode || ({})
    // For the node stored, and only while the form shows it; regtest has no public node to send through.
    readonly property bool sendsShown: localSends !== "" && !!sendNode.url && ndSource === "own"
                                       && storedSource === (ndOwnKind === "logos" ? "own-logos" : "own-address")
    property string sendsNote: ""
    readonly property string sendsServersNote: "The wallet hands your payment to a public node over Tor, then goes back to your node. That "
                                               + "node sees the payment but not your IP address, and your node's peers don't see it leave "
                                               + "your node first. Each send takes a few seconds more."
    readonly property string sendsNodeNote: ndOwnKind === "logos" && sendsRecommended === "node"
        ? "No public node is contacted. The Monero Node app sends it over Tor, so its peers can't tell it came from your node. "
          + "Until the node reaches Tor, the payment waits in it."
        : ndOwnKind === "logos"
        ? "No public node is contacted, but your node passes it to its peers from this computer's IP address, so they can tell it "
          + "came from you. On mainnet the Monero Node app can send over Tor."
        : "No public node is contacted, but your node passes it to its peers from its own IP address, unless it is set to send over Tor."
    // Your node in Logos sends over Tor only, and has no Tor peer yet: it holds payments until it has one.
    readonly property var nodeInLogos: node.mode === "local" && node.local ? node.local : ({})
    readonly property bool nodeHoldsSends: nodeInLogos.txProxyWaiting === true && localSends !== "servers"
    function setLocalSends(via) {
        root.sendsNote = ""
        logos.watch(backend.setLocalSends(via),
                    function (e) { root.sendsNote = e || "" },
                    function () { root.sendsNote = "The wallet backend did not answer." })
    }
    // The built-in Tor as the node module last saw it, on a route through it.
    readonly property var torView: node.tor || null
    property string torNote: ""
    onActiveNetworkChanged: {
        root.resetNodeForm()
        torUseAnswered = false; torUseNote = ""; nodeSetupNote = ""
        root.pendingSend = null   // an address for one network is no use on another
    }
    // The header's network picker: only while no wallet is open, opening or closing.
    readonly property bool canPickNetwork: ready && !torUseLocked
    onNodeCfgChanged: {
        if (root.nodeSavePending || root.nodeFormNetwork !== (root.nodeCfg.network || ""))
            root.resetNodeForm()
    }
    readonly property int selectedIndex: ready ? backend.selectedSubaddress : 0
    readonly property string selectedAddress: {
        if (!root.receiveRead) return ""
        var subs = receive.subaddresses || []
        if (root.selectedIndex >= 0 && root.selectedIndex < subs.length) return subs[root.selectedIndex].address
        return receive.address || ""
    }

    // ---- one error, one place (ADR-0013) ----
    // A sheet that starts a job (open, create, restore) stays open until the job settles: it closes on
    // success and shows the failure itself, in words. The page's error line hides while any sheet is up.
    property string sheetJob: ""
    property string sheetError: ""
    readonly property bool anySheetOpen: openWalletSheet.opened || createSheet.opened || seedSheet.opened
                                         || keysSheet.opened || addWalletSheet.opened || nodeSheet.opened || manageAddressesSheet.opened
                                         || passwordSheet.opened || secretsSheet.opened || forgetSheet.opened
    function friendlyError(e) {
        var t = String(e || "").replace(/^(open|create|restore|status|registry|change password|reveal seed|reveal view key|forget)\s*:\s*/i, "").trim()
        if (/invalid password|wrong password/i.test(t)) return "Wrong password. Try again."
        if (/already exists/i.test(t)) return "A wallet with this name already exists. Choose another name."
        if (/invalid (seed|mnemonic)|electrum/i.test(t)) return "That recovery phrase isn't valid. Check the 25 words."
        return t === "" ? "" : t.charAt(0).toUpperCase() + t.slice(1)
    }
    property string secretsError: ""
    function reveal(kind) {
        var pw = revealPw.text
        revealPw.text = ""
        root.secretsError = ""
        root.secretKind = kind
        var call = kind === "mnemonic seed" ? backend.revealSeed(pw) : backend.revealViewKey(pw)
        logos.watch(call, function (v) {
            root.shownSecret = v || ""
            if (!v) root.secretsError = root.friendlyError(backend.lastError || "wrong password")
        }, function () { root.shownSecret = ""; root.secretsError = "The wallet backend did not answer." })
    }
    function startSheetJob(kind, call) { root.sheetError = ""; root.sheetJob = kind; call() }
    function settleSheetJob(ok, err) {
        root.sheetJob = ""
        if (ok) { root.sheetError = ""; root.closeSheets(); return }
        root.sheetError = root.friendlyError(err)
        openPw.text = ""; cPw.text = ""; cPw2.text = ""; rPw.text = ""; kPw.text = ""
        oldPw.text = ""; newPw.text = ""; newPw2.text = ""
        backend.clearAndRefresh()   // the page line would repeat it once the sheet closes
    }
    // A refusal before any job starts arrives only as lastError.
    Connections {
        target: root.ready ? root.backend : null
        function onLastErrorChanged() {
            if (root.sheetJob !== "" && root.backend.lastError !== "" && root.backend.pendingJobId === "")
                root.settleSheetJob(false, root.backend.lastError)
        }
    }
    // When a send another app asked us to review settles, answer it: the txids once broadcast;
    // "cancelled" when the person cancels or dismisses it; "unknown" when the broadcast may or
    // may not have gone out, so the requester never retries it blindly.
    // A send handed over for review is on the sheet. The form above it is hidden meanwhile: its
    // fields hold whatever the person typed, not what they are being asked to approve.
    readonly property bool reviewingHandover: sendOpen && ((reviewSendId !== "" && backend.sendRequestId === reviewSendId)
                                                           || (!!backendReview.requestId && backend.sendRequestId === backendReview.requestId))
    // The backend no longer knows the send (it restarted, or the record went): the poll stops on
    // that error and the state would otherwise sit at its last value for good.
    readonly property bool sendGone: ready && sendOpen && backend.sendError === "unknown requestId"
    onSendChanged: root.answerReview()
    onSendGoneChanged: root.answerReview()
    onSendOpenChanged: {
        root.answerReview()
        if (!root.sendOpen) { root.reviewSendId = ""; root.reviewRequester = ""; root.reviewLastState = "" }
    }
    // Txids are the backend's string, as the sheet shows them.
    function answerReview() {
        if (root.reviewIntentId === "" || root.reviewSendId === "") return
        var st
        if (!root.sendOpen || backend.sendRequestId !== root.reviewSendId) st = "cancelled"   // cancelled or dismissed
        else if (root.sendGone) st = root.reviewLastState === "committing" ? "unknown" : "gone"
        else st = String(root.send.state || "")
        if (st === "preparing" || st === "previewed" || st === "committing" || st === "") {
            if (st !== "") root.reviewLastState = st
            return
        }
        var id = root.reviewIntentId
        root.reviewIntentId = ""
        if (st === "sent")
            logos.respond(id, true, ({ requestId: root.reviewSendId, txids: String(root.send.txids || "") }), "")
        else if (st === "gone")
            logos.respond(id, false, ({}), "the wallet backend no longer knows this send")
        else
            logos.respond(id, false, ({}), st === "failed" ? String(root.send.error || "failed") : st)
    }

    // When an unlock another app asked for settles, answer the requester; the shell returns them.
    onLastJobChanged: {
        if (root.sheetJob !== "" && lastJob.kind === root.sheetJob && (lastJob.state === "done" || lastJob.state === "failed"))
            root.settleSheetJob(lastJob.state === "done", lastJob.error)
        if (root.unlockRequestId === "" || !lastJob.kind) return
        if (lastJob.kind !== "open") return
        var opened = lastJob.state === "done"
        // Identity, not just success: a different wallet may have been opened from the list.
        var mine = opened && root.status.wallet === root.unlockWallet
        var err = !opened ? (lastJob.error || "open failed") : (mine ? "" : "a different wallet was opened")
        logos.respond(root.unlockRequestId, mine, ({}), err)
        root.unlockRequestId = ""
        root.unlockWallet = ""
    }

    // Two page spaces: the Wallets screen while nothing is open, the wallet's tabs once it is.
    // The harness navigates with these rather than clicking a tab: only the active StackLayout
    // page is in the visible scene, and a text-click on a TabButton is not a reliable switch.
    property int page: 0            // 0 Home, 1 Send, 2 Receive, 3 Activity, 4 Settings
    function selectTab(i) { root.page = i; tabs.currentIndex = i }
    // Put a requested send into the Send tab (monero.wallet.send) and show it. The person
    // still presses Review, checks the address and amount, and confirms: nothing else sends.
    // A held fill is dropped, not applied, once it is older than pendingSendTtlMs, when the
    // network changed under it, or when the wallet that opened cannot spend.
    function fillPendingSend() {
        var p = root.pendingSend
        root.pendingSend = null
        if (!p || root.viewOnly || root.sendOpen) return
        if (Date.now() - p.at > root.pendingSendTtlMs || p.network !== root.activeNetwork) return
        sendAddr.text = p.address
        sendAmt.text = p.amount
        root.filledBy = p.by
        root.filledAddress = p.address
        root.filledAmount = p.amount
        root.selectTab(1)   // Send
    }
    function clearFilledBy() { root.filledBy = ""; root.filledAddress = ""; root.filledAmount = "" }
    // The wallet forms are sheets, so there is no page index to select any more. One named
    // entry point instead — for a driver, and for the intent handler above.
    function selectNetwork(network) {
        if (root.ready && !root.busy && !root.walletOpen)
            backend.setActiveNetwork(network)
    }

    function openSheet(which) {
        if (which === "open")   { openWalletSheet.open(); return }
        if (which === "create") { createSheet.open();  return }
        if (which === "add")    { addWalletSheet.open(); return }
        if (which === "addresses") { manageAddressesSheet.open(); return }
        if (which === "seed")   { seedSheet.open();    return }
        if (which === "keys")   { keysSheet.open();    return }
        if (which === "node")   { nodeSheet.open();    return }
    }
    // Populate the node form from the active network's stored config, dropping any half-finished
    // edit. `clearNodePassword` is armed by the Clear stored button and, before this, was reset
    // only by Save or Revert — so it survived leaving the page and even a network switch, and the
    // next Save cleared a password the user never meant to touch.
    function resetNodeForm() {
        if (!ndHost) return
        var c = root.nodeCfg
        var local = c.mode === "local"
        var mine = c.own === true
        var picked = c.source === "default" || !c.url
        root.ndSource = local || mine ? "own" : "public"
        root.ndOwnKind = local ? "logos" : (mine ? "address" : (root.localOffered ? "logos" : "address"))
        root.ndPublicKind = picked || mine ? "picked" : "chosen"
        ndOwnAddr.text = mine ? (c.url || "") : ""
        ndUser.text = mine ? (c.username || "") : ""
        ndHost.text = !mine && !picked ? (c.url || "") : ""
        ndOnion.text = !mine && !picked ? (c.onionUrl || "") : ""
        root.ndOwnTor = c.reachThroughTor !== false
        var ownTor = !!c.proxy && c.proxy !== "tor"
        root.ndProxyText = ownTor ? c.proxy : ""
        root.ndWhichTor = ownTor ? "own" : "tor"
        ndTrusted.checked = !!c.trusted
        root.nodeIntentNote = ""
        root.torNote = ""
        ndPass.text = ""
        root.clearNodePassword = false
        root.nodeSavePending = false
        root.nodeFormNetwork = root.nodeCfg.network || ""
        root.ndStored = JSON.stringify(root.nodeDraft())
    }
    // The form as resetNodeForm() filled it: Done saves only a change from it.
    property string ndStored: ""
    function nodeDraftChanged() { return JSON.stringify(root.nodeDraft()) !== root.ndStored }
    // The node line for the sheet and Settings. In local mode it describes the node on this
    // device, including when it is stopped or serving another network.
    function nodeLine() {
        if (node.mode === "local") {
            var l = node.local || {}
            if (l.state === "unavailable") return "Local node: " + (l.error || "unavailable")
            if (l.state !== "running") return "Local node: " + (l.state || "unknown")
            if (l.network && l.network !== root.activeNetwork)
                return "Local node is running " + l.network + ", not " + root.activeNetwork
            if (node.reachable !== true) return "Local node: " + (node.error || "not answering yet")
            return "Local node · height " + node.height
                + (node.synced ? " · synced" : node.targetHeight > node.height
                   ? " / " + node.targetHeight + " · syncing" : " · waiting for peers")
        }
        return node.reachable === true
            ? ("Reachable · height " + node.height + " · " + (node.route === "proxied" ? "over Tor" : "direct") + " · " + (node.rttMs || 0) + "ms")
            : ("Node: " + (node.error || "unknown"))
    }
    function manageLocalNode() {
        root.nodeIntentNote = ""
        logos.request("monero.node.configure", ({ network: root.activeNetwork }), function (res) {
            if (res.ok) { backend.refreshLocalNode(); return }
            if (res.error === "cancelled") return
            root.nodeIntentNote = res.error === "unavailable"
                ? "The Monero node app is not installed."
                : "That request did not go through (" + res.error + ")."
        })
    }
    // The built-in Tor has its own app.
    function manageTor() {
        root.torNote = ""
        logos.request("tor.manage", ({}), function (res) {
            if (res.ok || res.error === "cancelled") return
            root.torNote = res.error === "unavailable" ? "The Tor app is not installed."
                                                        : "That request did not go through (" + res.error + ")."
        })
    }
    function torChipText() {
        var t = root.torView
        if (!t) return ""
        if (t.state === "ready") return t.socks ? "Connected to Tor" : "Tor's port is off"
        if (t.state === "connecting") return "Connecting to Tor… " + (t.progress || 0) + "%"
        if (t.state === "idle") return "Tor not started"
        return t.state === "blocked" ? "Tor can't connect" : "Tor is not available"
    }
    function torChipColor() {
        var t = root.torView
        if (t && t.state === "ready" && t.socks) return Theme.palette.success
        return t && (t.state === "connecting" || t.state === "idle") ? Theme.palette.warning : Theme.palette.error
    }
    // The host of http(s)://host:port/..., as the node module reads it (tor.rs host_of).
    function hostOf(url) {
        var rest = String(url || "").trim()
        var i = rest.indexOf("://")
        if (i >= 0) rest = rest.slice(i + 3)
        rest = rest.split(/[\/?#]/)[0]
        rest = rest.slice(rest.lastIndexOf("@") + 1)
        if (rest.charAt(0) === "[") return rest.slice(1).split("]")[0].toLowerCase()
        var c = rest.lastIndexOf(":")
        return (c >= 0 ? rest.slice(0, c) : rest).toLowerCase()
    }
    // lan, onion or internet, by the node module's classes (tor.rs is_own_network, is_onion); "" when empty.
    function addressKind(url) {
        var h = root.hostOf(url)
        if (h === "") return ""
        if (/\.onion$/.test(h)) return "onion"
        if (h === "localhost" || /\.(localhost|local|lan|home\.arpa)$/.test(h)) return "lan"
        var privateV4 = function (a, b) { return a === 127 || a === 10 || (a === 172 && b >= 16 && b <= 31) || (a === 192 && b === 168) }
        var v4 = h.match(/^(\d{1,3})\.(\d{1,3})\.\d{1,3}\.\d{1,3}$/)
        if (v4) return privateV4(+v4[1], +v4[2]) || (+v4[1] === 169 && +v4[2] === 254) || h === "0.0.0.0" ? "lan" : "internet"
        if (h.indexOf(":") < 0) return "internet"
        if (h === "::1" || h === "::") return "lan"
        var mapped = h.match(/^::ffff:(\d{1,3})\.(\d{1,3})\.\d{1,3}\.\d{1,3}$/)
        if (mapped) return privateV4(+mapped[1], +mapped[2]) ? "lan" : "internet"
        var s = h.indexOf("::") === 0 ? 0 : parseInt(h.split(":")[0], 16)
        return (s & 0xfe00) === 0xfc00 || (s & 0xffc0) === 0xfe80 ? "lan" : "internet"
    }
    // The engine trusts only a loopback daemon (wallet_runtime isLoopback), so Trusted shows only there.
    function isLoopback(url) {
        var h = root.hostOf(url)
        return h === "127.0.0.1" || h === "localhost" || h === "::1"
    }
    // For the radios and a driver: where the chain comes from, and optionally the choice under it.
    function chooseNodeSource(source, kind) {
        if (source === "own") {
            if (root.ndSource !== "own" && root.nodeCfg.mode !== "local" && root.nodeCfg.own !== true)
                root.ndOwnKind = root.localOffered ? "logos" : "address"
            root.ndSource = "own"
            if ((kind === "logos" && root.localOffered) || kind === "address") root.ndOwnKind = kind
        } else if (source === "public") {
            root.ndSource = "public"
            if (kind === "picked" || kind === "chosen") root.ndPublicKind = kind
        }
    }
    // What Save stores for the choice on screen. A hidden field sends what is stored, never its edits.
    function nodeDraft() {
        var c = root.nodeCfg
        var proxy = !root.ndUsesTor ? (c.proxy || "") : (root.ndWhichTor === "own" ? root.ndProxyText.trim() : "")
        var cfg = null
        if (root.ndSource === "own" && root.ndOwnKind === "logos") {
            // The record keeps its remote half as stored; without "password" the backend keeps that too.
            cfg = { mode: "local", url: c.url || "", onionUrl: c.onionUrl || "", username: c.username || "", proxy: c.proxy || "",
                    trusted: !!c.trusted, own: c.own === true, reachThroughTor: c.reachThroughTor !== false, source: c.source || "external" }
            return cfg
        }
        if (root.ndSource === "own") {
            var url = ndOwnAddr.text.trim()
            cfg = { mode: "remote", own: true, url: url, onionUrl: "", username: ndUser.text.trim(), proxy: proxy,
                    reachThroughTor: root.ndOwnTor, trusted: root.isLoopback(url) && ndTrusted.checked }
            // Omitting password KEEPS the stored one; "" clears it.
            if (ndPass.text !== "") cfg.password = ndPass.text
            else if (root.clearNodePassword) cfg.password = ""
            return cfg
        }
        if (root.ndPublicKind === "picked") return { mode: "remote", source: "default", proxy: proxy }
        var direct = ndHost.text.trim()
        cfg = { mode: "remote", url: direct, onionUrl: ndOnion.text.trim(), proxy: proxy, trusted: false }
        // A login stored for this address stays with it, and only with it.
        if (c.own !== true && c.source !== "default" && direct === (c.url || "")) cfg.username = c.username || ""
        else { cfg.username = ""; cfg.password = "" }
        return cfg
    }
    // Save is offered only for a choice that can be stored. Hidden fields never gate it.
    function nodeDraftReady() {
        if (!root.ready || root.busy || root.torUseLocked) return false
        // Empty means the form holds no other network's config, which must still be able to save.
        if (root.nodeFormNetwork !== "" && root.nodeFormNetwork !== root.activeNetwork) return false
        if (root.ndUsesTor && root.ndWhichTor === "own" && root.ndProxyText.trim() === "") return false
        if (root.ndSource === "own") return root.ndOwnKind === "logos" ? root.localOffered : ndOwnAddr.text.trim() !== ""
        return root.ndPublicKind === "picked" || ndHost.text.trim() !== ""
    }
    function localNodeLine() {
        if (root.localNode.available !== true)
            return "The Monero Node app isn't running a node for " + (root.activeNetwork || "this network") + " on this computer."
        return "Node on this device: " + ((root.localNode.status || {}).state || "unknown")
    }
    function parseQr(s) { try { return s ? JSON.parse(s) : null } catch (e) { return null } }
    function qrRuns(qr) {
        const runs = []
        for (let y = 0; y < qr.size; y++) {
            let x = 0
            while (x < qr.size) {
                if (qr.bits.charAt(y * qr.size + x) !== "1") { x++; continue }
                const start = x
                while (x < qr.size && qr.bits.charAt(y * qr.size + x) === "1") x++
                runs.push([start, y, x - start])
            }
        }
        return runs
    }
    function hideSecret() { root.shownSecret = ""; root.secretKind = "" }

    // Copy without a C++ round trip: QML runs in the shell process, and a TextEdit's copy()
    // is the only clipboard the ui_qml sandbox exposes. Kept off-screen and cleared after use
    // so nothing lingers in a visible item.
    TextEdit { id: clipHelper; visible: false; width: 0; height: 0 }

    // The receive QR: plain rectangles, one per run of dark modules. The sandbox refuses every URL import
    // (data: URIs included) and a Canvas never receives paint() in this host. Literal black on white:
    // a QR is a contrast target, not a themed surface.
    component QrView: Rectangle {
        id: qrv
        property int size: 220
        readonly property var qr: root.ready ? root.parseQr(backend.qrModulesJson) : null
        readonly property int quiet: 2
        readonly property int cell: qr ? Math.max(1, Math.floor(size / (qr.size + quiet * 2))) : 0
        color: "#ffffff"
        implicitWidth: qr ? cell * (qr.size + quiet * 2) : 0
        implicitHeight: implicitWidth
        Repeater {
            model: qrv.qr ? root.qrRuns(qrv.qr) : []
            Rectangle {
                required property var modelData
                x: (modelData[0] + qrv.quiet) * qrv.cell; y: (modelData[1] + qrv.quiet) * qrv.cell
                width: modelData[2] * qrv.cell; height: qrv.cell; color: "#000000"
            }
        }
    }

    // An "i" beside a choice; its dialog holds the explanation, one paragraph per line.
    component ChoiceInfo: LogosInfoButton {
        id: choiceInfo
        property var lines: []   // [{ name: objectName, text: StyledText }]
        dialogContentItem: ColumnLayout {
            spacing: Theme.spacing.medium
            Repeater {
                model: choiceInfo.lines
                LogosText {
                    required property var modelData
                    objectName: modelData.name || ""
                    Layout.fillWidth: true; Layout.preferredWidth: 1; wrapMode: Text.Wrap; textFormat: Text.StyledText
                    color: Theme.palette.textSecondary; text: modelData.text || ""
                }
            }
        }
    }

    // One "Sending payments" route under Your own node.
    component SendsOption: RowLayout {
        id: sendsOption
        property string via: ""
        property string label: ""
        property string note: ""
        Layout.fillWidth: true
        spacing: Theme.spacing.small
        LogosRadioButton { objectName: "localSends_" + sendsOption.via; checkable: false; checked: root.localSends === sendsOption.via
                           text: sendsOption.label; onClicked: if (!checked) root.setLocalSends(sendsOption.via) }
        LogosBadge { objectName: "localSendsRecommended_" + sendsOption.via; visible: root.sendsRecommended === sendsOption.via
                     text: "Recommended"; color: Theme.palette.success }
        ChoiceInfo { objectName: "localSendsInfo_" + sendsOption.via; title: sendsOption.label
                     lines: [{ name: "localSendsNote_" + sendsOption.via, text: sendsOption.note }] }
        Item { Layout.fillWidth: true }
    }

    // One "Use Tor for" option: its label and tags; what happens, pros and cons behind its "i".
    component TorUseOption: RowLayout {
        id: option
        property string prefix: ""
        property string mode: ""
        property bool checked: false
        property bool choosable: true
        property bool explained: true
        // For a node you choose rather than one picked for you.
        property bool chosen: false
        signal picked()
        readonly property var copy: option.chosen
            ? Object.assign({}, root.torUseCopy[mode] || ({}), { happens: root.torUseChosenHappens[mode] })
            : (root.torUseCopy[mode] || ({}))
        Layout.fillWidth: true
        spacing: Theme.spacing.small
        LogosRadioButton { objectName: option.prefix + option.mode; checkable: false; checked: option.checked
                           enabled: option.choosable; text: option.copy.label || ""; onClicked: option.picked() }
        LogosBadge { objectName: option.prefix + "recommended_" + option.mode; visible: option.mode === "identifying"
                     text: "Recommended"; color: Theme.palette.success }
        ChoiceInfo {
            objectName: option.prefix + "info_" + option.mode
            visible: option.explained
            title: option.copy.label || ""
            lines: [["What happens", "happens_", option.copy.happens], ["Pros", "pros_", option.copy.pros], ["Cons", "cons_", option.copy.cons]]
                   .map(function (l) { return { name: option.prefix + l[1] + option.mode, text: "<b>" + l[0] + ":</b> " + (l[2] || "") } })
        }
        Item { Layout.fillWidth: true }
    }
    property string copied: ""
    Timer { id: copiedTimer; interval: 1400; onTriggered: root.copied = "" }
    function copyText(what, text) {
        if (!text) return
        clipHelper.text = text
        clipHelper.selectAll()
        clipHelper.copy()
        clipHelper.text = ""
        root.copied = what
        copiedTimer.restart()
    }
    function shortId(s) { return s && s.length > 20 ? s.slice(0, 10) + "…" + s.slice(-8) : (s || "") }
    function whenOf(ts) { return ts ? new Date(ts * 1000).toLocaleString(Qt.locale(), Locale.ShortFormat) : "—" }
    function xmrOf(atomic) { return root.ready ? backend.formatXmr(String(atomic || "0")) : "" }
    // monero zeroes an outgoing amount when every output came back to the same account, "so that
    // it's less confusing" (wallet2.cpp, process_new_transaction). The raw row then reads
    // −0.000000000000 XMR, which is faithful and unreadable: only the fee actually left.
    function isSelfSend(r) { return !!r && r.direction === "out" && r.amount === "0" }

    // ---- display helpers (ADR-0004, ADR-0007) ----
    // An XMR amount as people read it: the engine's 12 decimals without trailing zeros, at least one.
    function trimXmr(s) {
        var t = String(s === undefined || s === null ? "" : s).trim()
        if (t === "" || t.indexOf(".") < 0) return t
        t = t.replace(/0+$/, "")
        return t.charAt(t.length - 1) === "." ? t + "0" : t
    }
    // The network chip's state, said once (ADR-0002): what a person needs, not the heights.
    function chipState() {
        if (!root.ready) return "Connecting…"
        if (root.walletOpen) {
            if (root.engineBusy) return "Working…"
            if (status.route === "waiting_for_tor") return "Waiting for Tor"
            if (!root.engineConnected) {
                if (status.route === "catch_up" && status.synchronized) return "Moving to Tor…"
                if (root.connectGrace) return status.route === "tor" ? "Connecting over Tor…" : "Connecting…"
                return "Not connected"
            }
            if (!status.synchronized) return (status.route === "catch_up" ? "Catching up " : "Syncing ") + root.syncPct + "%"
            if (status.route === "tor") return "Over Tor"
            return node.mode === "local" ? "Your node" : "Synced"
        }
        if (root.nodeSetupNeeded) return "Not set up"
        if (node.mode === "local") return node.reachable === true ? "Your node" : "Your node: " + (((node.local || {}).state) || "not running")
        if (root.nodeWaitsForTor) return "Connecting over Tor" + (root.torProgress ? " " + root.torProgress : "…")
        if (node.reachable === false) return "Unreachable"
        if (node.reachable === true) return node.route === "proxied" ? "Over Tor" : "Direct"
        return "Connecting…"
    }
    function chipColor() { return root.chipColorFor(root.chipState()) }
    function chipColorFor(s) {
        if (s === "Not connected" || s === "Unreachable" || s.indexOf("Your node: ") === 0) return Theme.palette.error
        if (s === "Not set up" || s === "Waiting for Tor" || s.indexOf("Connecting") === 0 || s.indexOf("Moving") === 0 || s.indexOf("Catching up") === 0 || s.indexOf("Syncing") === 0)
            return Theme.palette.warning
        return root.displayedNetwork === "mainnet" ? Theme.palette.success : Theme.palette.accentOrange
    }
    // The chip's tooltip: the detail the chip leaves out.
    function chipDetail() {
        var lines = []
        if (root.walletOpen && !root.engineBusy)
            lines.push("Block " + (status.walletHeight || 0) + " of " + root.chainHeight + " (" + root.syncPct + "%)")
        lines.push(root.nodeLine())
        return lines.join("\n")
    }
    // The node line in words (ADR-0010); nodeLine() keeps the heights for the details.
    function plainNodeLine() {
        if (node.mode === "local") return root.nodeLine()
        if (node.reachable === true)
            return "Connected to " + (root.storedSource === "public-picked" ? "a public node" : "your chosen node") + ", "
                   + (node.route === "proxied" ? "over Tor" : "directly") + " · " + (node.rttMs || 0) + " ms"
        if (root.nodeWaitsForTor) return "Starting Tor to reach the node" + (root.torProgress ? " (" + root.torProgress + ")" : "") + "."
        return node.reachable === false ? "Can't reach the node" + (node.error ? ": " + node.error : "") : ""
    }
    // Which own address a string is, for Send (ADR-0008): -1 when it isn't this wallet's.
    function ownAddressIndex(a) {
        var t = String(a || "").trim()
        if (t === "" || !root.receiveRead) return -1
        if (t === receive.address) return 0
        var subs = receive.subaddresses || []
        for (var i = 0; i < subs.length; i++) if (subs[i].address === t) return subs[i].index
        return -1
    }
    // Subaddresses that have received a payment, read from Activity (the engine has no "used" flag).
    readonly property var usedSubaddresses: {
        var used = {}
        root.history.forEach(function (r) { if (r.direction === "in" && r.subaddrIndex !== undefined) used[r.subaddrIndex] = true })
        return used
    }
    // The newest subaddress nothing was paid to yet: what Receive leads with (ADR-0009). -1 if none.
    readonly property int freshSubaddress: {
        var subs = root.receiveRead ? (receive.subaddresses || []) : []
        for (var i = subs.length - 1; i > 0; i--)
            if (!root.usedSubaddresses[subs[i].index] && !root.appLabel(subs[i].label)) return subs[i].index
        return -1
    }
    // A label another app wrote as "app:rest" (Muster writes "muster:share"): the app, and the rest.
    function appLabel(l) { var m = String(l || "").match(/^([a-z][a-z0-9_-]{1,31}):(.*)$/); return m ? m[1] : "" }
    function labelRest(l) { var a = root.appLabel(l); return a ? String(l).slice(a.length + 1) : String(l || "") }
    // The address list as shown: the main address, then the newest first, so a new one is in view.
    readonly property var receiveRows: {
        var subs = root.receiveRead ? (receive.subaddresses || []).slice() : []
        return subs.sort(function (x, y) { return x.index === 0 ? -1 : y.index === 0 ? 1 : y.index - x.index })
    }
    readonly property var selectedSub: {
        var subs = root.receiveRead ? (receive.subaddresses || []) : []
        for (var i = 0; i < subs.length; i++) if (subs[i].index === root.selectedIndex) return subs[i]
        return ({})
    }
    function addressTitle(sub) {
        if (!sub || sub.index === undefined) return ""
        if (sub.index === 0) return "Main address" + (sub.label && sub.label !== "Primary account" ? " · " + sub.label : "")
        var a = root.appLabel(sub.label)
        return a !== "" ? root.appName(a) + " · " + root.labelRest(sub.label) : (sub.label || "Address " + sub.index)
    }
    // Creating an address and saving a label each take seconds in the engine: the list says so until
    // the change shows in what the backend publishes, or 30 s pass.
    property bool creatingAddress: false
    property int createdFrom: 0
    property int justCreated: -1
    property int savingLabelIndex: -1
    property string savingLabelText: ""
    Timer { id: receiveWaitTimer; interval: 30000; onTriggered: { root.creatingAddress = false; root.savingLabelIndex = -1 } }
    function createAddress(label) {
        root.createdFrom = (receive.subaddresses || []).length
        root.creatingAddress = true
        receiveWaitTimer.restart()
        backend.createSubaddress(label)
    }
    function saveLabel(index, text) {
        root.labelIndex = -1
        root.savingLabelIndex = index
        root.savingLabelText = text
        receiveWaitTimer.restart()
        backend.setSubaddressLabel(index, text)
    }
    onReceiveChanged: {
        var subs = root.receiveRead ? (receive.subaddresses || []) : []
        if (root.creatingAddress && subs.length > root.createdFrom) {
            root.creatingAddress = false
            root.justCreated = subs[subs.length - 1].index
        }
        if (root.savingLabelIndex >= 0)
            for (var i = 0; i < subs.length; i++)
                if (subs[i].index === root.savingLabelIndex && (subs[i].label || "") === root.savingLabelText) root.savingLabelIndex = -1
    }
    function appName(a) { return a ? a.charAt(0).toUpperCase() + a.slice(1) : "" }
    function shortAddress(a) { var t = String(a || ""); return t.length > 24 ? t.slice(0, 10) + "…" + t.slice(-10) : t }
    function elideName(n) { return n.length > 20 ? n.slice(0, 19) + "…" : n }
    // The open wallet's description, as typed at Create: kept in the backend's registry (ADR-0006).
    readonly property string walletLabel: (status.meta && status.meta.label) ? String(status.meta.label) : ""

    // ---- first visit (ADR-0003) ----
    // An install from before "Use Tor for" keeps its routing, not chosen; direct is the one to point out.
    readonly property bool upgradedDirect: torUseUnchosen && torUseInfo.existing === true && torUse === "none"
    // Never weaker than what is stored: Everything stays Everything, otherwise Only what identifies you.
    readonly property string recommendedTorUse: torUse === "all" ? "all" : "identifying"
    function useRecommended() {
        root.resetNodeForm()
        root.saveNodeSetup(root.recommendedTorUse)
    }
    // A choice stored by a click says so (ADR-0011).
    property string torUseSaved: ""
    Timer { id: torUseSavedTimer; interval: 4000; onTriggered: root.torUseSaved = "" }
    // Drop a revealed secret whenever it stops being this wallet's, on this page — not only
    // when the user happens to press Hide or the one Close button. Any holder of either role
    // can close the session out from under this view.
    function closeSheets() {
        openWalletSheet.close(); createSheet.close(); seedSheet.close(); addWalletSheet.close(); manageAddressesSheet.close()
        passwordSheet.close(); secretsSheet.close(); forgetSheet.close()
        keysSheet.close(); nodeSheet.close()
    }
    onWalletOpenChanged: {
        root.hideSecret()
        if (root.walletOpen) { root.closeSheets(); if (root.pendingSend) root.fillPendingSend() }
        else {
            // A fill belongs to the wallet it was shown in: never carry it, unattributed, into the next.
            if (root.showFilledBy) { sendAddr.text = ""; sendAmt.text = "" }
            root.clearFilledBy()
            // Closing the wallet with a handed-over send still undecided declines it: the sheet lives
            // in the tab space, which is gone, and the requester should not wait out the preview.
            if (root.reviewingHandover && (root.send.state === "preparing" || root.send.state === "previewed"))
                backend.cancelSend()
        }
    }
    onPageChanged: if (root.page !== 4) root.hideSecret()

    // The title row's right side: view-only, the network chip, Close wallet.
    readonly property bool compact: width < 480
    Component {
        id: headerActions
        RowLayout {
            spacing: Theme.spacing.small
            LogosBadge {
                objectName: "viewOnlyBadge"
                visible: root.viewOnly
                text: "VIEW-ONLY"
                color: Theme.palette.warning
            }
            // Network and state, as one chip: it opens the Network sheet (network, chain source, Tor).
            // Green = real coins, orange = a test network; yellow / red while something waits or fails.
            LogosBadge {
                id: networkChip
                objectName: "networkChip"
                visible: root.ready
                signal clicked()
                onClicked: nodeSheet.open()
                text: (root.displayedNetwork || "—") + (root.chipState() !== "" ? " · " + root.chipState() : "")
                color: root.chipColor()
                HoverHandler { id: networkChipHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: networkChip.clicked() }
                ToolTip.visible: networkChipHover.hovered
                ToolTip.text: root.chipDetail()
                ToolTip.delay: 400
                Accessible.name: "Network: " + text
            }
            // The open wallet as a pill: its name and a close icon, the way back to the list (ADR-0005).
            Rectangle {
                id: walletPill
                objectName: "walletPill"
                visible: root.walletOpen || root.status.state === "opening" || root.status.state === "closing"
                Layout.alignment: Qt.AlignVCenter
                implicitHeight: 28
                implicitWidth: pillRow.implicitWidth + 16
                radius: height / 2
                // Hovering the close icon lights the whole pill, so it reads as "close this wallet".
                color: pillClose.isActive ? Theme.palette.surface : "transparent"
                border.width: 1
                border.color: pillClose.isActive ? Theme.palette.textTertiary : Theme.palette.border
                ToolTip.text: root.walletLabel !== "" ? root.walletLabel : "The open wallet"
                ToolTip.visible: pillHover.hovered && root.walletOpen
                ToolTip.delay: 400
                HoverHandler { id: pillHover }
                RowLayout {
                    id: pillRow
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left; anchors.leftMargin: 12
                    spacing: 2
                    LogosText { objectName: "walletPillName"; textFormat: Text.PlainText; font.pixelSize: Theme.typography.secondaryText
                                text: root.status.state === "opening" ? "Opening…" : root.status.state === "closing" ? "Closing…"
                                      : root.elideName(root.status.wallet || "") }
                    LogosIconButton {
                        id: pillClose
                        objectName: "closeWalletButton"
                        visible: root.walletOpen
                        flat: true; size: 22; iconSize: 12
                        iconSource: LogosIcons.close
                        iconColor: isActive ? Theme.palette.text : Theme.palette.textTertiary
                        enabled: root.ready && !root.busy
                        Accessible.name: "Close wallet " + (root.status.wallet || "")
                        ToolTip.text: "Close wallet"; ToolTip.visible: hovered; ToolTip.delay: 400
                        onClicked: { root.hideSecret(); backend.closeWallet() }
                    }
                }
            }
            Item { visible: root.compact; Layout.fillWidth: true }
        }
    }

    // The title row spans the window; the content under it is capped and centred at 560, like the
    // Bitcoin, Ethereum, Keycard and Signer apps (ADR-0001).
    readonly property int contentMax: 560
    ColumnLayout {
        anchors.fill: parent; anchors.margins: 16
        spacing: 10

        // Top bar, as in the Bitcoin and Ethereum wallets: title, help and one line on the left; the
        // network chip on the right. The chip says the network and its state once (ADR-0002).
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.spacing.medium
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.spacing.small
                    LogosText { objectName: "walletTitle"; text: "Monero Wallet"; color: Theme.palette.text; font.pixelSize: 28
                                font.weight: Theme.typography.weightBold }
                    LogosInfoButton {
                        objectName: "walletHelp"
                        title: "Monero Wallet"
                        Accessible.name: "Help: Monero Wallet"
                        text: "Hold, send and receive Monero. Payments are private by default: the chain hides who paid whom and how much. "
                              + "The wallet reads the chain from your own node or from public nodes, set per network under the network chip."
                    }
                    Item { Layout.fillWidth: true }
                }
                LogosText { objectName: "walletSubtitle"; color: Theme.palette.textSecondary
                            font.pixelSize: Theme.typography.secondaryText; Layout.fillWidth: true; elide: Text.ElideRight
                            text: "Private payments: hold, send and receive Monero." }
            }
            // Wide: beside the title. Narrow (phone): on their own row under it (ADR-0001).
            Loader { active: !root.compact; visible: active; sourceComponent: headerActions; Layout.alignment: Qt.AlignVCenter }
        }
        Loader { active: root.compact; visible: active; sourceComponent: headerActions; Layout.fillWidth: true }


        // ================= A WALLET IS OPEN =================
        LogosTabBar {
            id: tabs; visible: root.walletOpen; Layout.fillWidth: true
            // NOT `currentIndex: root.page`. TabBar assigns currentIndex itself on a click,
            // which breaks a declarative binding for good — after the first click the pane
            // still followed selectTab while the highlight stayed behind. The strip notifies,
            // selectTab assigns both. No loop: assigning an unchanged index emits nothing.
            onCurrentIndexChanged: root.selectTab(currentIndex)
            LogosTabButton { text: "Balance" }
            LogosTabButton { text: "Send" }
            LogosTabButton { text: "Receive" }
            LogosTabButton { text: "Activity" }
            LogosTabButton { text: "Settings" }
        }

        // Notices and errors sit under the tab bar, so the title and the tabs never move when one
        // comes or goes (ADR-0002).
        LogosNotice {
            objectName: "nodeHoldsSendsNotice"
            Layout.fillWidth: true
            Layout.maximumWidth: root.contentMax; Layout.alignment: Qt.AlignHCenter
            shown: root.ready && root.nodeHoldsSends
            title: "Your node is waiting for Tor"
            // The Monero Node module's reason already says payments wait, and for what.
            message: (root.nodeInLogos.txProxyReason || "Payments you send wait in your node until it reaches Tor.")
                     + " In Activity they show as pending, and they don't go out over the ordinary network."
            actions: [ LogosButton { objectName: "nodeHoldsSendsButton"; text: "Open Monero Node"; enabled: root.ready
                                     onClicked: root.manageLocalNode() } ]
        }

        LogosText { objectName: "errorLine"; visible: root.ready && backend.lastError !== "" && !root.anySheetOpen; text: root.ready ? backend.lastError : ""; textFormat: Text.PlainText; wrapMode: Text.Wrap; Layout.fillWidth: true; color: Theme.palette.error
                    Layout.maximumWidth: root.contentMax; Layout.alignment: Qt.AlignHCenter }

        // A send whose outcome is unknown is reported HERE, above the tabs, not inside the Send
        // tab: the tab space is hidden whenever the wallet is not open, and the engine dying is
        // both what makes the outcome unknown AND what closes the wallet. Inside the sheet this
        // banner was invisible in exactly the case it exists for.
        // A LogosFrame with warning-coloured text, not a tinted Rectangle: the family paints no
        // coloured banner fills, and there is no token for one — the weight comes from the words
        // and from `palette.warning`, which stays legible on whatever the frame sits on.
        // The frame's contentItem, NOT a child: LogosFrame overrides none, so a plain child
        // would be laid out on top of the frame's own content item rather than inside it.
        LogosFrame {
            objectName: "sendUnknownBanner"
            visible: root.ready && send.state === "unknown"
            Layout.fillWidth: true
            Layout.maximumWidth: root.contentMax; Layout.alignment: Qt.AlignHCenter
            contentItem: ColumnLayout {
                spacing: Theme.spacing.tiny
                LogosText { text: "A transaction's outcome is unknown"; wrapMode: Text.Wrap; Layout.fillWidth: true
                            color: Theme.palette.warning }
                LogosText { textFormat: Text.PlainText; wrapMode: Text.Wrap; Layout.fillWidth: true; color: Theme.palette.textSecondary
                            text: send.error || "" }
                LogosText { wrapMode: Text.Wrap; Layout.fillWidth: true; color: Theme.palette.textSecondary
                            text: "Check Activity once the wallet re-syncs, before sending again." }
                LogosButton { objectName: "dismissUnknownButton"; text: "Dismiss"; onClicked: backend.dismissSend() }
            }
        }

        // ================= NO WALLET OPEN: the Wallets screen =================
        // Shaped like the keystore's Accounts screen: a heading, one row of actions, and the
        // list. The forms are modal sheets rather than a second tab strip — a six-tab strip
        // above a two-row list made the list look like one option among six, and left four
        // tabs' worth of empty form on screen whenever the user was not filling one in.
        ColumnLayout {
            objectName: "walletsPage"
            visible: root.ready && !root.walletOpen
            Layout.fillWidth: true; Layout.fillHeight: true
            Layout.maximumWidth: root.contentMax; Layout.alignment: Qt.AlignHCenter
            spacing: Theme.spacing.small

            // The list reloads when it is shown: wallet files can change outside this app (ADR-0006).
            onVisibleChanged: if (visible && root.ready) backend.clearAndRefresh()

            // A network's first visit asks one thing (ADR-0003), as the Bitcoin wallet does: the
            // recommended setup in one tap, or the Network sheet to customise it. Wallets wait for it.
            LogosFrame {
                objectName: "quickSetup"
                visible: root.nodeSetupNeeded
                Layout.fillWidth: true
                contentItem: ColumnLayout {
                    spacing: Theme.spacing.small
                    LogosText { objectName: "quickSetupTitle"; text: "Connect to " + (root.torUseNetwork || "this network")
                                font.pixelSize: 18; font.weight: Theme.typography.weightBold; textFormat: Text.PlainText }
                    // An install from before this setting connected directly; say so before offering Tor.
                    LogosText {
                        objectName: "quickSetupText"
                        Layout.fillWidth: true; wrapMode: Text.Wrap
                        color: Theme.palette.textSecondary
                        text: (root.upgradedDirect ? "This wallet connected directly so far. " : "")
                              + (root.recommendedTorUse === "all"
                                 ? "Recommended: keep using Tor for everything, as you set it."
                                 : "Recommended: a public Monero node, with Tor for anything that identifies you. "
                                   + "Nobody learns your IP address with your payments, and there is nothing to set up.")
                    }
                    LogosText { objectName: "quickSetupNote"; visible: text !== "" && !nodeSheet.opened; Layout.fillWidth: true
                                wrapMode: Text.Wrap; textFormat: Text.PlainText; color: Theme.palette.error; text: root.nodeSetupNote }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.spacing.small
                        LogosButton {
                            objectName: "quickSetupRecommended"
                            variant: LogosButton.Variant.Primary
                            text: root.torUseSending ? "Connecting…" : "Use recommended"
                            enabled: root.ready && !root.torUseSending
                            onClicked: root.useRecommended()
                        }
                        LogosButton {
                            objectName: "quickSetupCustomise"
                            text: "Customise…"
                            enabled: root.ready && !root.torUseSending
                            onClicked: nodeSheet.open()
                        }
                        Item { Layout.fillWidth: true }
                    }
                }
            }

            Item { visible: root.nodeSetupNeeded; Layout.fillHeight: true; Layout.fillWidth: true }

            // Once set up: one way to add a wallet (ADR-0006); what can't act yet isn't shown.
            RowLayout {
                Layout.fillWidth: true
                visible: !root.nodeSetupNeeded
                spacing: Theme.spacing.small
                LogosText { text: "Wallets"; font.pixelSize: 18; font.weight: Theme.typography.weightBold }
                Item { Layout.fillWidth: true }
                LogosButton { objectName: "addWalletButton"; text: "Add wallet"
                              variant: LogosButton.Variant.Primary
                              enabled: root.ready && !root.busy; onClicked: addWalletSheet.open() }
            }

            // One container for both the empty state and the list, so the empty state is
            // centred in the space the list would have filled rather than pinned to the top.
            Item {
                Layout.fillWidth: true; Layout.fillHeight: true
                visible: !root.nodeSetupNeeded

                LogosText {
                    objectName: "walletsEmpty"
                    anchors.centerIn: parent
                    visible: root.walletsOnNetwork.length === 0
                    color: Theme.palette.textSecondary
                    text: "No wallets on " + (root.activeNetwork || "this network") + " yet. Add one to start."
                }

                ListView {
                    objectName: "walletsList"
                    anchors.fill: parent
                    clip: true
                    spacing: Theme.spacing.small
                    model: root.walletsOnNetwork
                    // A card per wallet, tap to open (ADR-0006).
                    delegate: LogosFrame {
                        id: walletCard
                        objectName: "walletCard_" + modelData.name
                        width: ListView.view.width
                        contentItem: RowLayout {
                            spacing: Theme.spacing.small
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                // A wallet name is user-typed, so PlainText: LogosText is AutoText.
                                LogosText { text: modelData.name; textFormat: Text.PlainText; font.weight: Theme.typography.weightBold
                                            Layout.fillWidth: true; elide: Text.ElideRight }
                                LogosText { visible: !!modelData.label; text: modelData.label || ""; textFormat: Text.PlainText
                                            color: Theme.palette.textSecondary; Layout.fillWidth: true; elide: Text.ElideRight }
                                LogosText { text: (modelData.network || "Network checked when opened") + (modelData.viewOnly ? " · view-only" : "")
                                            textFormat: Text.PlainText; color: Theme.palette.textTertiary; font.pixelSize: Theme.typography.secondaryText }
                            }
                            LogosIconButton {
                                objectName: "forgetWallet_" + modelData.name
                                visible: root.canForget
                                flat: true
                                iconSource: LogosIcons.trash
                                iconColor: isActive ? Theme.palette.error : Theme.palette.textTertiary
                                enabled: root.ready && !root.busy
                                Accessible.name: "Forget wallet " + modelData.name
                                ToolTip.text: "Forget this wallet"; ToolTip.visible: hovered; ToolTip.delay: 400
                                onClicked: { root.forgetTarget = modelData.name; forgetSheet.open() }
                            }
                            LogosButton {
                                objectName: "openWallet_" + modelData.name
                                text: "Open"
                                enabled: root.ready && !root.busy
                                onClicked: root.openWalletNamed(modelData.name)
                            }
                        }
                        TapHandler { enabled: root.ready && !root.busy
                                     onTapped: root.openWalletNamed(modelData.name) }
                    }
                }
            }
        }

        StackLayout {
            visible: root.walletOpen
            Layout.fillWidth: true; Layout.fillHeight: true
            currentIndex: root.page

            // Balance (ADR-0007): one card, trimmed amounts, "Available" for what can be spent now.
            // No Refresh: the backend follows balance events and polls every 3 s behind them.
            Item {
            ColumnLayout {
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(root.contentMax, parent.width)
                spacing: Theme.spacing.medium
                LogosStatCard {
                    objectName: "balanceCard"
                    Layout.fillWidth: true
                    label: "Balance"
                    value: root.balancesRead ? root.trimXmr(balances.balanceXmr) + " XMR" : "— XMR"
                    caption: !root.balancesRead ? "Read once the wallet has synced"
                             : balances.balance === balances.unlocked ? "All of it is available"
                             : "Available now: " + root.trimXmr(balances.unlockedXmr) + " XMR"
                }
                LogosText { objectName: "balanceText"; visible: false; textFormat: Text.PlainText
                            text: root.balancesRead ? (root.trimXmr(balances.balanceXmr) + " XMR") : "— XMR" }
                LogosText { objectName: "unlockedText"; visible: false; textFormat: Text.PlainText
                            text: root.balancesRead ? ("Available: " + root.trimXmr(balances.unlockedXmr) + " XMR") : "Available: —" }
                // Catching up or waiting for Tor, said under the balance it limits, not above the tabs.
                LogosText { objectName: "torRouteLine"; visible: root.walletOpen && text !== ""; text: root.routeLine(); textFormat: Text.PlainText
                            wrapMode: Text.Wrap; Layout.fillWidth: true; color: Theme.palette.textSecondary }
                RowLayout {
                    visible: root.balancesRead && balances.balance !== balances.unlocked
                    Layout.fillWidth: true
                    spacing: Theme.spacing.tiny
                    LogosText { objectName: "lockedNote"; Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.palette.textSecondary
                                text: "Money you just received can be spent after 10 confirmations, about 20 minutes." }
                    LogosInfoButton {
                        objectName: "lockedInfo"
                        title: "Why some money waits"
                        text: "A Monero payment can be spent once 10 more blocks are on top of it, about 20 minutes. "
                              + "It protects the payment against the chain being reorganised underneath it."
                    }
                }
            }
            }

            // Send (ADR-0008): framed Recipient / Amount / Fee blocks as in the Bitcoin and Ethereum wallets,
            // a reason whenever Review is off, then one card for confirming and one for the result.
            ScrollView {
                id: sendScroll
                clip: true
                contentWidth: availableWidth
                ColumnLayout {
                    // The column centred in a full-width scroll area, so the bar sits at the edge (ADR-0001).
                    readonly property real room: sendScroll.availableWidth - sendScroll.effectiveScrollBarWidth
                    width: Math.min(root.contentMax, room)
                    x: (room - width) / 2
                    spacing: Theme.spacing.small
                    LogosNotice { objectName: "viewOnlySendNote"; Layout.fillWidth: true; shown: root.viewOnly
                                  title: "View-only wallet"; message: "It can see payments but not spend: it has no spend key." }
                    // Another app filled these (monero.wallet.send): who asked, above what they asked for,
                    // gone once the person types over either field.
                    LogosNotice { objectName: "sendFilledBy"; Layout.fillWidth: true; severity: LogosNotice.Warning
                                  shown: root.showFilledBy && !root.reviewingHandover
                                  message: "Filled in by " + (root.filledBy || "another app") + ". Check the address and amount: nothing is sent unless you review and confirm here." }
                    LogosFrame {
                        objectName: "sendRecipientCard"
                        // Hidden while a send is on the card below, a handed-over one included: the form
                        // holds what the person typed, not what they are asked to approve.
                        visible: !root.sendOpen
                        Layout.fillWidth: true
                        contentItem: ColumnLayout {
                            spacing: Theme.spacing.small
                            LogosText { text: "Recipient"; font.weight: Theme.typography.weightBold }
                            LogosTextField { id: sendAddr; objectName: "sendAddressField"; placeholderText: "A Monero address"
                                             Layout.fillWidth: true; enabled: !root.viewOnly && !root.sendOpen }
                            LogosText { objectName: "sendOwnAddressNote"; visible: root.ownAddressIndex(sendAddr.text) >= 0
                                        Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.palette.textSecondary
                                        text: "This is one of your own addresses: the money comes back to this wallet, less the fee." }
                        }
                    }
                    LogosFrame {
                        objectName: "sendAmountCard"
                        visible: !root.sendOpen
                        Layout.fillWidth: true
                        contentItem: ColumnLayout {
                            spacing: Theme.spacing.small
                            LogosText { text: "Amount"; font.weight: Theme.typography.weightBold }
                            LogosTextField { id: sendAmt; objectName: "sendAmountField"; placeholderText: "0.0 XMR"; Layout.fillWidth: true
                                             enabled: !root.viewOnly && !root.sendOpen
                                             validator: RegularExpressionValidator { regularExpression: /^[0-9]*\.?[0-9]{0,12}$/ } }
                            LogosText { objectName: "sendAvailable"; Layout.fillWidth: true; color: Theme.palette.textSecondary
                                        textFormat: Text.PlainText
                                        text: root.balancesRead ? "Available: " + root.trimXmr(balances.unlockedXmr) + " XMR" : "Available: —" }
                            // The fee priority as one row of radio buttons, as in the Ethereum wallet (ADR-0008).
                            // Monero's engine prices the fee only when it builds the payment, so the amount
                            // shows on the confirm card. `prioIndex` 0..3 = Default/Low/Medium/High.
                            // A Flow, so the four options wrap on a phone instead of widening the block.
                            Flow {
                                id: prio
                                objectName: "priorityRow"
                                property int prioIndex: 0
                                Layout.topMargin: Theme.spacing.small
                                Layout.fillWidth: true
                                spacing: Theme.spacing.medium
                                LogosText { text: "Fee"; color: Theme.palette.textSecondary; font.pixelSize: Theme.typography.secondaryText
                                            height: 32; verticalAlignment: Text.AlignVCenter }
                                Repeater {
                                    model: ["Default", "Low", "Medium", "High"]
                                    LogosRadioButton {
                                        required property string modelData
                                        required property int index
                                        objectName: "priority" + modelData
                                        text: modelData
                                        checkable: false
                                        checked: prio.prioIndex === index
                                        enabled: !root.sendOpen
                                        onClicked: prio.prioIndex = index
                                    }
                                }
                            }
                            LogosText { Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.palette.textTertiary
                                        font.pixelSize: Theme.typography.secondaryText
                                        text: "Low is cheapest and can take longer when the chain is busy. You see the fee before you confirm." }
                        }
                    }
                    LogosText { objectName: "sendError"; visible: root.ready && backend.sendError !== ""; text: root.ready ? backend.sendError : ""; textFormat: Text.PlainText; color: Theme.palette.error; wrapMode: Text.Wrap; Layout.fillWidth: true }
                    LogosText { objectName: "sendWaitNote"; visible: status.waitingForTor === true && !root.sendOpen; wrapMode: Text.Wrap; Layout.fillWidth: true
                                color: Theme.palette.textSecondary; text: "You can send once the wallet has moved to Tor." }
                    LogosButton {
                        objectName: "reviewButton"; text: "Review"
                        visible: !root.sendOpen
                        Layout.fillWidth: true
                        variant: LogosButton.Variant.Primary
                        enabled: root.ready && !root.viewOnly && !root.sendOpen && status.waitingForTor !== true
                                 && sendAddr.text !== "" && sendAmt.text !== "" && sendAmt.text !== "."
                        onClicked: backend.prepareSend(JSON.stringify({ address: sendAddr.text.trim(), amountXmr: sendAmt.text, priority: prio.prioIndex }))
                    }
                    // The confirm card, then the result card. What it governs is BROADCAST: the engine signed at build.
                    LogosFrame {
                        objectName: "sendCard"
                        visible: root.sendOpen
                        Layout.fillWidth: true
                        contentItem: ColumnLayout {
                            spacing: Theme.spacing.small
                            LogosText { objectName: "reviewRequester"; visible: root.reviewingHandover; textFormat: Text.PlainText
                                        wrapMode: Text.Wrap; Layout.fillWidth: true; color: Theme.palette.warning
                                        text: (send.requester ? "Prepared by " + send.requester
                                                              : "Sent here for review by " + (root.reviewRequester || root.backendReview.requester || "another app"))
                                              + ". It was prepared outside this wallet: check the address and amount. Nothing is sent unless you confirm here." }
                            LogosText { objectName: "sendState"; textFormat: Text.PlainText; font.pixelSize: 18; font.weight: Theme.typography.weightBold
                                        text: send.state === "preparing" ? "Preparing your payment…"
                                              : send.state === "previewed" ? "Confirm payment"
                                              : send.state === "committing" ? "Sending…"
                                              : send.state === "sent" ? (root.nodeHoldsSends ? "Waiting in your node" : "Sent")
                                              : send.state === "failed" ? "Not sent" : (send.state || "") }
                            LogosText { visible: send.state === "preparing"; Layout.fillWidth: true; wrapMode: Text.Wrap
                                        color: Theme.palette.textTertiary; font.pixelSize: Theme.typography.secondaryText
                                        text: "Monero mixes your coins with decoys from the chain, so nobody can tell which ones you spent. This takes a few seconds." }
                            GridLayout {
                                visible: !!root.sendPreview
                                columns: 2; columnSpacing: Theme.spacing.medium; rowSpacing: Theme.spacing.tiny
                                Layout.fillWidth: true
                                LogosText { text: "To"; color: Theme.palette.textSecondary }
                                LogosText { objectName: "previewTo"; textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere; Layout.fillWidth: true
                                            text: root.sendPreview ? (root.sendToSelf ? "Your own address · " : "") + root.sendPreview.destination : "" }
                                LogosText { text: "Amount"; color: Theme.palette.textSecondary }
                                LogosText { objectName: "previewAmount"; textFormat: Text.PlainText
                                            text: root.sendPreview ? root.trimXmr(root.sendPreview.amountXmr) + " XMR" : "" }
                                LogosText { text: "Fee"; color: Theme.palette.textSecondary }
                                LogosText { objectName: "previewFee"; textFormat: Text.PlainText
                                            text: root.sendPreview ? root.trimXmr(root.sendPreview.feeXmr) + " XMR" : "" }
                                LogosText { text: "Total"; color: Theme.palette.textSecondary; font.weight: Theme.typography.weightBold }
                                LogosText { objectName: "previewTotal"; textFormat: Text.PlainText; font.weight: Theme.typography.weightBold
                                            text: root.sendPreview ? root.trimXmr(root.sendPreview.totalXmr) + " XMR" : "" }
                            }
                            // The privacy the Network sheet promised, said where it matters.
                            LogosText { objectName: "sendRouteLine"; visible: send.state === "previewed" && text !== ""; Layout.fillWidth: true
                                        wrapMode: Text.Wrap; color: Theme.palette.textSecondary
                                        text: root.nodeHoldsSends || root.localSends === "node" ? "It goes out through your node."
                                              : status.route === "tor" ? "It goes out over Tor: the node never sees your IP address."
                                              : status.route === "direct" ? "It goes out directly: the node can see your IP address." : "" }
                            LogosText { objectName: "sendSentLine"; visible: send.state === "sent"; textFormat: Text.PlainText
                                        wrapMode: Text.Wrap; Layout.fillWidth: true; color: Theme.palette.textSecondary
                                        text: (root.nodeHoldsSends ? "Handed to your node, which holds it until it reaches Tor."
                                                                   : "It is on its way; it shows in Activity.")
                                              + (send.txids ? "" : " Its transaction ID appears in Activity once the wallet re-syncs.") }
                            RowLayout {
                                visible: send.state === "sent" && !!send.txids
                                Layout.fillWidth: true
                                LogosText { objectName: "sentTxid"; textFormat: Text.PlainText; Layout.fillWidth: true; elide: Text.ElideMiddle
                                            color: Theme.palette.textTertiary; text: send.txids ? "Transaction " + send.txids : "" }
                                LogosCopyButton { objectName: "copySentTxid"; value: send.txids || ""; Accessible.name: "Copy transaction ID" }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.spacing.small
                                LogosButton { objectName: "confirmSendButton"; text: "Send"; variant: LogosButton.Variant.Primary
                                              visible: send.state === "previewed"; onClicked: backend.confirmSend() }
                                LogosButton {
                                    objectName: "viewInActivityButton"
                                    text: "View in Activity"
                                    visible: send.state === "sent"
                                    onClicked: { backend.dismissSend(); root.selectTab(3) }
                                }
                                LogosButton {
                                    objectName: "sendDismissButton"
                                    text: root.sendLive ? "Cancel" : "Done"
                                    visible: send.state !== "committing"
                                    onClicked: { if (root.sendLive) backend.cancelSend(); else backend.dismissSend() }
                                }
                                Item { Layout.fillWidth: true }
                            }
                        }
                    }
                    // A payment that went out clears the form, so it can't be sent twice by accident (ADR-0008).
                    Connections {
                        target: root
                        function onSendChanged() {
                            // A handed-over send never came from the form, so the form keeps its text.
                            if (!root.reviewingHandover && (root.send.state === "sent" || root.send.state === "unknown")) { sendAddr.text = ""; sendAmt.text = "" }
                        }
                    }
                }
            }

            // Receive (ADR-0009): two blocks, the address and a request for an amount, then the list of
            // addresses, newest first. The QR, the request and every copy follow the selected address.
            ScrollView {
                id: receiveScroll
                clip: true
                contentWidth: availableWidth
                ColumnLayout {
                    id: receivePane
                    readonly property real room: receiveScroll.availableWidth - receiveScroll.effectiveScrollBarWidth
                    width: Math.min(root.contentMax, room)
                    x: (room - width) / 2
                    spacing: Theme.spacing.small

                    // Receive leads with a fresh subaddress, once per open wallet; the person's own pick stays.
                    property bool picked: false
                    Connections {
                        target: root
                        function onWalletOpenChanged() { receivePane.picked = false }
                        function onFreshSubaddressChanged() { receivePane.pickFresh() }
                    }
                    function pickFresh() {
                        if (receivePane.picked || !root.walletOpen || !root.receiveRead) return
                        if (root.freshSubaddress > 0 && root.selectedIndex === 0) backend.selectSubaddress(root.freshSubaddress)
                        receivePane.picked = true
                    }
                    onVisibleChanged: if (visible) pickFresh()

                    // Which address, as a dropdown, and Manage addresses beside it (ADR-0009): the list, New
                    // address and labels live in their own sheet.
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.spacing.small
                        // Two lines per address, the label and the address shortened (ADR-0009): a picker of its
                        // own, styled as a LogosComboBox, since that one draws a single line.
                        Rectangle {
                            id: addressPicker
                            objectName: "addressPicker"
                            Layout.fillWidth: true
                            implicitHeight: 52
                            radius: Theme.spacing.small
                            color: Theme.palette.surface
                            border.width: 1
                            border.color: pickerHover.hovered || addressPopup.opened ? Theme.palette.textTertiary : Theme.palette.border
                            HoverHandler { id: pickerHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: addressPopup.opened ? addressPopup.close() : addressPopup.open() }
                            Accessible.role: Accessible.ComboBox
                            Accessible.name: "Address: " + root.addressTitle(root.selectedSub)
                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12
                                spacing: Theme.spacing.small
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    LogosText { objectName: "addressPickerTitle"; Layout.fillWidth: true; elide: Text.ElideRight; textFormat: Text.PlainText
                                                text: root.addressTitle(root.selectedSub) + (root.usedSubaddresses[root.selectedIndex] ? " · received" : "") }
                                    LogosText { Layout.fillWidth: true; elide: Text.ElideRight; textFormat: Text.PlainText
                                                color: Theme.palette.textTertiary; font.pixelSize: Theme.typography.secondaryText
                                                text: root.shortAddress(root.selectedAddress) }
                                }
                                LogosText { text: "▾"; color: Theme.palette.textSecondary }
                            }
                            Popup {
                                id: addressPopup
                                objectName: "addressPopup"
                                y: parent.height + 4
                                width: parent.width
                                height: Math.min(addressList.contentHeight + 8, 360)
                                padding: 4
                                background: Rectangle { color: Theme.palette.surface; radius: Theme.spacing.small
                                                        border.width: 1; border.color: Theme.palette.border }
                                contentItem: ListView {
                                    id: addressList
                                    clip: true
                                    model: root.receiveRows
                                    delegate: Rectangle {
                                        id: pickRow
                                        required property var modelData
                                        width: ListView.view.width
                                        implicitHeight: 48
                                        radius: 4
                                        color: modelData.index === root.selectedIndex || rowHover.hovered ? Theme.palette.background : "transparent"
                                        HoverHandler { id: rowHover }
                                        TapHandler { onTapped: { backend.selectSubaddress(pickRow.modelData.index); addressPopup.close() } }
                                        ColumnLayout {
                                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                                            spacing: 0
                                            LogosText { Layout.fillWidth: true; elide: Text.ElideRight; textFormat: Text.PlainText
                                                        font.weight: pickRow.modelData.index === root.selectedIndex ? Theme.typography.weightBold : Theme.typography.weightRegular
                                                        text: root.addressTitle(pickRow.modelData) + (root.usedSubaddresses[pickRow.modelData.index] ? " · received" : "") }
                                            LogosText { Layout.fillWidth: true; elide: Text.ElideRight; textFormat: Text.PlainText
                                                        color: Theme.palette.textTertiary; font.pixelSize: Theme.typography.secondaryText
                                                        text: root.shortAddress(pickRow.modelData.address) }
                                        }
                                    }
                                }
                            }
                        }
                        LogosButton { objectName: "manageAddressesButton"; text: "Manage addresses"; onClicked: manageAddressesSheet.open() }
                    }

                    // ---- the address ----
                    LogosFrame {
                        objectName: "receiveAddressCard"
                        Layout.fillWidth: true
                        contentItem: ColumnLayout {
                            spacing: Theme.spacing.small
                            LogosText { objectName: "receiveAddressTitle"; font.weight: Theme.typography.weightBold; textFormat: Text.PlainText
                                        Layout.fillWidth: true; elide: Text.ElideRight
                                        text: root.selectedIndex === 0 ? "Main address" : root.addressTitle(root.selectedSub) }
                            LogosText { objectName: "receiveIntro"; Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.palette.textSecondary
                                        font.pixelSize: Theme.typography.secondaryText
                                        text: root.selectedIndex === 0
                                              ? "Anyone you give it to can link your payments together. For more privacy, give each payer a new address (Manage addresses): they all arrive in this wallet."
                                              : "Give it to one payer. Each payer gets their own; they all arrive in this wallet, and nobody can tell they belong together." }
                            // As in the Ethereum wallet's Receive: the QR centred, the whole address under it,
                            // and Copy as an icon right after it (ADR-0009).
                            QrView { objectName: "qrBox"; size: 200; Layout.alignment: Qt.AlignHCenter; Layout.topMargin: Theme.spacing.small
                                     visible: !!qr && wantAmt.text === ""; Layout.bottomMargin: Theme.spacing.medium }
                            RowLayout {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.maximumWidth: parent.width
                                spacing: Theme.spacing.tiny
                                LogosSelectableText { objectName: "receiveAddress"; Layout.fillWidth: true; Layout.maximumWidth: 440
                                                      horizontalAlignment: Text.AlignHCenter; wrapMode: TextEdit.WrapAnywhere
                                                      font.family: Theme.typography.mono; font.pixelSize: Theme.typography.secondaryText
                                                      text: root.receiveRead ? (root.selectedAddress || "—") : "—" }
                                LogosCopyButton { objectName: "copyAddressButton"; value: root.selectedAddress; enabled: !!root.selectedAddress
                                                  Layout.alignment: Qt.AlignVCenter
                                                  Accessible.name: "Copy address"; ToolTip.text: "Copy address"; ToolTip.visible: hovered; ToolTip.delay: 400 }
                            }
                        }
                    }

                    // ---- a request for an amount ----
                    LogosFrame {
                        objectName: "paymentRequestCard"
                        Layout.fillWidth: true
                        contentItem: ColumnLayout {
                            spacing: Theme.spacing.small
                            LogosText { text: "Request an amount"; font.weight: Theme.typography.weightBold }
                            LogosText { Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.palette.textSecondary
                                        font.pixelSize: Theme.typography.secondaryText
                                        text: "Optional. A wallet that scans the request fills in the amount for this address." }
                            // Clear is an icon inside the field, not a button beside it.
                            LogosTextField {
                                id: wantAmt; objectName: "receiveAmountField"; placeholderText: "0.0 XMR"
                                Layout.fillWidth: true
                                rightPadding: text !== "" ? 36 : leftPadding
                                validator: RegularExpressionValidator { regularExpression: /^[0-9]*\.?[0-9]{0,12}$/ }
                                onTextChanged: backend.setReceiveAmount(text)
                                LogosIconButton {
                                    objectName: "receiveAmountClear"
                                    visible: wantAmt.text !== ""
                                    anchors.right: parent.right; anchors.rightMargin: 6
                                    anchors.verticalCenter: parent.verticalCenter
                                    flat: true; size: 24; iconSize: 12
                                    iconSource: LogosIcons.close
                                    Accessible.name: "Clear the amount"
                                    onClicked: wantAmt.text = ""
                                }
                            }
                            QrView { objectName: "qrBoxRequest"; size: 200; Layout.alignment: Qt.AlignHCenter; Layout.topMargin: Theme.spacing.small
                                     visible: !!qr && wantAmt.text !== ""; Layout.bottomMargin: Theme.spacing.medium }
                            RowLayout {
                                visible: wantAmt.text !== ""
                                Layout.alignment: Qt.AlignHCenter
                                Layout.maximumWidth: parent.width
                                spacing: Theme.spacing.tiny
                                LogosSelectableText { objectName: "receiveUriText"; Layout.fillWidth: true; Layout.maximumWidth: 440
                                                      horizontalAlignment: Text.AlignHCenter; wrapMode: TextEdit.WrapAnywhere
                                                      font.family: Theme.typography.mono; font.pixelSize: Theme.typography.secondaryText
                                                      text: root.ready ? (backend.receiveUri || "—") : "—" }
                                LogosCopyButton { objectName: "copyUriButton"; value: root.ready ? backend.receiveUri : ""
                                                  enabled: root.ready && backend.receiveUri !== ""; Layout.alignment: Qt.AlignVCenter
                                                  Accessible.name: "Copy payment request"; ToolTip.text: "Copy request"; ToolTip.visible: hovered; ToolTip.delay: 400 }
                            }
                        }
                    }

                }
            }

            // Activity — a row expands into the detail monero-wallet-gui shows on a transaction:
            // date, amount, fee, confirmations, blockheight, payment ID, destinations, txid.
            ColumnLayout {
                LogosText { objectName: "historyEmpty"; visible: root.historyRead && root.history.length === 0; text: "No transactions yet."
                            Layout.fillWidth: true; Layout.maximumWidth: root.contentMax; Layout.alignment: Qt.AlignHCenter }
                LogosText { visible: !root.historyRead; text: "—"; Layout.fillWidth: true; Layout.maximumWidth: root.contentMax; Layout.alignment: Qt.AlignHCenter }
                LogosText { objectName: "copiedNoteActivity"; visible: root.copied !== ""; color: Theme.palette.textSecondary
                            textFormat: Text.PlainText; text: root.copied + " copied to the clipboard"
                            Layout.fillWidth: true; Layout.maximumWidth: root.contentMax; Layout.alignment: Qt.AlignHCenter }
                ListView {
                    objectName: "historyList"
                    Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                    spacing: Theme.spacing.small
                    model: root.history
                    ScrollBar.vertical: LogosScrollBar {}
                    // A card per payment, tap for its details (ADR-0012), as in the Bitcoin wallet's Activity.
                    // The list spans the width (its bar at the edge); each card sits in the centred 560 column.
                    delegate: Item {
                        id: txSlot
                        required property var modelData
                        width: ListView.view.width
                        implicitHeight: txRow.implicitHeight
                    LogosFrame {
                        id: txRow
                        readonly property var modelData: txSlot.modelData
                        width: Math.min(root.contentMax, txSlot.width - 16)
                        anchors.horizontalCenter: parent.horizontalCenter
                        readonly property bool open: root.openTx === modelData.txid
                        readonly property bool self: root.isSelfSend(modelData)
                        readonly property bool incoming: modelData.direction === "in"
                        TapHandler { onTapped: root.openTx = (root.openTx === modelData.txid ? "" : modelData.txid) }
                        contentItem: ColumnLayout {
                            id: txCol
                            spacing: 4
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.spacing.small
                                LogosText { objectName: "txKind"; textFormat: Text.PlainText; font.weight: Theme.typography.weightBold
                                            text: txRow.self ? "To yourself" : txRow.incoming ? "Received" : "Sent" }
                                LogosText { textFormat: Text.PlainText; color: Theme.palette.textTertiary; font.pixelSize: Theme.typography.secondaryText
                                            text: root.whenOf(modelData.timestamp) }
                                Item { Layout.fillWidth: true }
                                // The amount that moved; to yourself, only the fee left the wallet.
                                LogosText { objectName: "txAmount"; textFormat: Text.PlainText
                                            color: txRow.incoming ? Theme.palette.success : Theme.palette.text
                                            text: txRow.self ? "−" + root.trimXmr(modelData.feeXmr) + " XMR fee"
                                                  : (txRow.incoming ? "+" : "−") + root.trimXmr(modelData.amountXmr) + " XMR" }
                            }
                            LogosText { objectName: "txState"; textFormat: Text.PlainText; font.pixelSize: Theme.typography.secondaryText
                                        color: modelData.failed ? Theme.palette.error
                                               : (modelData.pending || modelData.confirmations < 10) ? Theme.palette.warning : Theme.palette.textTertiary
                                        text: modelData.failed ? "Failed"
                                              : modelData.pending ? "Pending, not in a block yet"
                                              : modelData.confirmations < 10 ? "Confirming · " + modelData.confirmations + " of 10"
                                              : "Confirmed" }
                            GridLayout {
                                visible: txRow.open
                                columns: 2; columnSpacing: 14; rowSpacing: 3
                                Layout.fillWidth: true
                                LogosText { text: "Date"; color: Theme.palette.textTertiary; font.pixelSize: 11 }
                                LogosText { textFormat: Text.PlainText; font.pixelSize: 11; text: root.whenOf(modelData.timestamp) }
                                LogosText { text: "Amount"; color: Theme.palette.textTertiary; font.pixelSize: 11 }
                                LogosText { textFormat: Text.PlainText; font.pixelSize: 11; wrapMode: Text.Wrap
                                            Layout.fillWidth: true
                                            text: root.isSelfSend(modelData)
                                                  ? "— (every output came back to this account; only the fee left)"
                                                  : (root.trimXmr(modelData.amountXmr) + " XMR") }
                                LogosText { text: "Fee"; color: Theme.palette.textTertiary; font.pixelSize: 11 }
                                LogosText { textFormat: Text.PlainText; font.pixelSize: 11
                                            text: modelData.direction === "in" ? "—  (paid by the sender)" : root.trimXmr(modelData.feeXmr) + " XMR" }
                                LogosText { text: "Confirmations"; color: Theme.palette.textTertiary; font.pixelSize: 11 }
                                LogosText { textFormat: Text.PlainText; font.pixelSize: 11
                                            text: modelData.failed ? "— (failed)"
                                                  : (modelData.pending ? "0 (unconfirmed)" : String(modelData.confirmations)) }
                                LogosText { text: "Blockheight"; color: Theme.palette.textTertiary; font.pixelSize: 11 }
                                LogosText { textFormat: Text.PlainText; font.pixelSize: 11
                                            text: modelData.height ? String(modelData.height) : "—" }
                                LogosText { text: "Payment ID"; color: Theme.palette.textTertiary; font.pixelSize: 11 }
                                LogosText { textFormat: Text.PlainText; font.pixelSize: 11; text: modelData.paymentId || "—" }
                                LogosText { text: "Description"; color: Theme.palette.textTertiary; font.pixelSize: 11 }
                                LogosText { textFormat: Text.PlainText; font.pixelSize: 11; text: modelData.description || "—" }
                                LogosText { text: "Sent to"; color: Theme.palette.textTertiary; font.pixelSize: 11
                                            visible: modelData.direction !== "in" }
                                LogosText { textFormat: Text.PlainText; font.pixelSize: 11; wrapMode: Text.WrapAnywhere
                                            Layout.fillWidth: true
                                            visible: modelData.direction !== "in"
                                            // wallet2 records destinations only for transfers this wallet made.
                                            text: (modelData.destinations && modelData.destinations.length)
                                                  ? modelData.destinations.map(function (d) { return d.address }).join("\n")
                                                  : "not recorded by the wallet" }
                                LogosText { text: "Received on"; color: Theme.palette.textTertiary; font.pixelSize: 11
                                            visible: modelData.direction === "in" }
                                LogosText { textFormat: Text.PlainText; font.pixelSize: 11
                                            visible: modelData.direction === "in"
                                            text: modelData.subaddrIndex ? ("subaddress #" + modelData.subaddrIndex) : "—" }
                                LogosText { text: "Transaction ID"; color: Theme.palette.textTertiary; font.pixelSize: 11 }
                                RowLayout {
                                    Layout.fillWidth: true
                                    LogosText { objectName: "txidText"; textFormat: Text.PlainText; font.pixelSize: 11
                                                wrapMode: Text.WrapAnywhere; Layout.fillWidth: true; text: modelData.txid }
                                    LogosCopyButton { objectName: "copyTxidButton"; value: modelData.txid; Accessible.name: "Copy transaction ID"
                                                      ToolTip.text: "Copy"; ToolTip.visible: hovered; ToolTip.delay: 400 }
                                }
                            }
                        }
                    }
                    }
                }
                // No Refresh: history follows the sync height on the backend's 3 s poll (ADR-0006).
            }

            // Settings — wallet management and the remote node, where monero-wallet-gui keeps them.
            ScrollView {
                id: settingsScroll
                objectName: "settingsScroll"
                clip: true
                contentWidth: availableWidth
                ColumnLayout {
                    readonly property real room: settingsScroll.availableWidth - settingsScroll.effectiveScrollBarWidth
                    width: Math.min(root.contentMax, room)
                    x: (room - width) / 2
                    spacing: 8
                    // The wallet's own actions as rows that open their sheets (ADR-0014): a password or a
                    // secret is typed and shown in a sheet that forgets it on close, not left on the page.
                    LogosText { text: "Wallet"; font.pixelSize: 16 }
                    component SettingsRow: LogosFrame {
                        id: settingsRow
                        property string name: ""
                        property string title: ""
                        property string detail: ""
                        signal chosen()
                        Layout.fillWidth: true
                        contentItem: RowLayout {
                            spacing: Theme.spacing.small
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                LogosText { text: settingsRow.title; font.weight: Theme.typography.weightBold }
                                LogosText { text: settingsRow.detail; Layout.fillWidth: true; wrapMode: Text.Wrap
                                            color: Theme.palette.textSecondary; font.pixelSize: Theme.typography.secondaryText }
                            }
                            LogosButton { objectName: settingsRow.name; text: "Open"; enabled: settingsRow.enabled; onClicked: settingsRow.chosen() }
                        }
                    }
                    SettingsRow { name: "changePasswordOpen"; title: "Change password"; enabled: !root.busy
                                  detail: "The password that opens this wallet on this computer."
                                  onChosen: passwordSheet.open() }
                    SettingsRow { name: "secretsOpen"; title: "Recovery phrase and keys"; enabled: !root.busy
                                  detail: root.viewOnly ? "Show the view key. A view-only wallet has no recovery phrase."
                                                        : "Show the 25-word recovery phrase or the view key, behind your password."
                                  onChosen: secretsSheet.open() }

                    // ---- Node: the Node sheet's shape, read-only ----
                    // wallet2 binds its node at the open and saves are refused while one is open, so this
                    // shows the stored choice; the sheet on the Wallets screen changes it.
                    LogosText { text: "Network and node"; font.pixelSize: 16; Layout.topMargin: Theme.spacing.large }
                    ColumnLayout {
                        id: settingsNode
                        objectName: "settingsNodePane"
                        Layout.fillWidth: true
                        spacing: Theme.spacing.small
                        readonly property int indent: Theme.spacing.xlarge + Theme.spacing.small
                        readonly property string src: root.storedSource
                        readonly property bool own: src.indexOf("own") === 0
                        readonly property string kind: root.addressKind(root.nodeCfg.url || "")
                        readonly property bool ownTor: !!root.nodeCfg.proxy && root.nodeCfg.proxy !== "tor"
                        readonly property bool viaTor: own
                            ? src === "own-address" && (kind === "onion" || (kind === "internet" && root.nodeCfg.reachThroughTor !== false))
                            : root.torUse !== "none"

                        LogosNotice { objectName: "settingsNodeLocked"; Layout.fillWidth: true; shown: true
                                      message: "These settings apply when a wallet opens. To change them, close the wallet, then tap the network chip at the top." }
                        LogosText { text: "Where the wallet gets Monero's chain"; font.weight: Theme.typography.weightBold }

                        RowLayout {
                            spacing: Theme.spacing.small
                            LogosRadioButton { objectName: "settingsSourceOwn"; enabled: false; checkable: false; checked: settingsNode.own; text: "Your own node" }
                            LogosText { text: "· the most private"; color: Theme.palette.textTertiary }
                            Item { Layout.fillWidth: true }
                        }
                        ColumnLayout {
                            visible: settingsNode.own
                            Layout.fillWidth: true
                            Layout.leftMargin: settingsNode.indent
                            spacing: Theme.spacing.small
                            LogosRadioButton { objectName: "settingsOwnInLogos"; enabled: false; checkable: false
                                               checked: settingsNode.src === "own-logos"; text: "In Logos" }
                            LogosText { objectName: "settingsLocalNode"; visible: settingsNode.src === "own-logos"; Layout.leftMargin: settingsNode.indent
                                        Layout.fillWidth: true; wrapMode: Text.Wrap; textFormat: Text.PlainText; color: Theme.palette.textSecondary
                                        text: root.localNodeLine() + ((node.local || {}).rpcUrl ? " · " + node.local.rpcUrl : "") }
                            LogosRadioButton { objectName: "settingsOwnAtAddress"; enabled: false; checkable: false
                                               checked: settingsNode.src === "own-address"; text: "At an address" }
                            ColumnLayout {
                                visible: settingsNode.src === "own-address"
                                Layout.fillWidth: true
                                Layout.leftMargin: settingsNode.indent
                                spacing: Theme.spacing.tiny
                                LogosText { objectName: "settingsOwnAddress"; Layout.fillWidth: true; Layout.preferredWidth: 1; wrapMode: Text.WrapAnywhere; textFormat: Text.PlainText
                                            color: Theme.palette.textSecondary; text: root.nodeCfg.url || "" }
                                LogosText { objectName: "settingsOwnRoute"; visible: text !== ""; Layout.fillWidth: true; wrapMode: Text.Wrap
                                            color: Theme.palette.textSecondary
                                            text: settingsNode.kind === "lan" ? "Reached directly. Tor can't reach your network."
                                                  : settingsNode.kind === "onion" ? "Always reached through Tor." : "" }
                                LogosSwitch { objectName: "settingsOwnTorSwitch"; visible: settingsNode.kind === "internet"; enabled: false; checkable: false
                                              checked: root.nodeCfg.reachThroughTor !== false; text: "Reach it through Tor" }
                                WhichTor { prefix: "settingsOwn"; visible: settingsNode.viaTor; readOnly: true
                                           choice: settingsNode.ownTor ? "own" : "tor"; proxy: settingsNode.ownTor ? root.nodeCfg.proxy : "" }
                            }
                        }

                        RowLayout {
                            spacing: Theme.spacing.small
                            LogosRadioButton { objectName: "settingsSourcePublic"; enabled: false; checkable: false; checked: !settingsNode.own; text: "Public sources" }
                            Item { Layout.fillWidth: true }
                        }
                        ColumnLayout {
                            visible: !settingsNode.own
                            Layout.fillWidth: true
                            Layout.leftMargin: settingsNode.indent
                            spacing: Theme.spacing.small
                            LogosRadioButton { objectName: "settingsPublicPicked"; enabled: false; checkable: false
                                               checked: settingsNode.src === "public-picked"; text: "A node picked for you" }
                            StoredAddresses { prefix: "settingsPicked"; visible: settingsNode.src === "public-picked"; Layout.leftMargin: settingsNode.indent }
                            LogosRadioButton { objectName: "settingsPublicChosen"; enabled: false; checkable: false
                                               checked: settingsNode.src === "public-chosen"; text: "A node you choose" }
                            StoredAddresses { prefix: "settingsChosen"; visible: settingsNode.src === "public-chosen"; Layout.leftMargin: settingsNode.indent }
                            ColumnLayout {
                                objectName: "settingsTorUsePane"
                                visible: root.torUse !== ""
                                Layout.fillWidth: true
                                Layout.topMargin: Theme.spacing.small
                                spacing: Theme.spacing.tiny
                                LogosText { text: "Use Tor for"; font.weight: Theme.typography.weightBold }
                                Repeater {
                                    model: root.torUseModes
                                    TorUseOption {
                                        required property string modelData
                                        prefix: "settingsTorUse_"
                                        mode: modelData
                                        chosen: settingsNode.src === "public-chosen"
                                        checked: root.torUse === modelData
                                        explained: false
                                        choosable: false
                                    }
                                }
                                LogosText { objectName: "settingsTorUseNetwork"; Layout.fillWidth: true; wrapMode: Text.Wrap
                                            color: Theme.palette.textTertiary; text: root.torUseNetworkLine() }
                            }
                            WhichTor { prefix: "settings"; visible: settingsNode.viaTor; readOnly: true
                                       choice: settingsNode.ownTor ? "own" : "tor"; proxy: settingsNode.ownTor ? root.nodeCfg.proxy : "" }
                        }

                        LogosText { objectName: "settingsNodeStatus"; Layout.topMargin: Theme.spacing.small; Layout.fillWidth: true
                                    wrapMode: Text.Wrap; textFormat: Text.PlainText; color: Theme.palette.textSecondary; text: root.plainNodeLine() }
                        LogosText { textFormat: Text.PlainText; color: Theme.palette.textSecondary; text: "Network: " + root.displayedNetwork }
                    }

                    LogosText { textFormat: Text.PlainText; color: Theme.palette.textTertiary
                                text: "Engine: monero_c " + (status.libraryVersion || "") + " (LGPL-3.0, dynamically linked)" }
                    Item { Layout.fillHeight: true }
                }
            }
        }
    }

    // ── the wallet forms, as modal sheets ──────────────────────────────────────────────────
    // Declared outside the layout: a Dialog inside a ColumnLayout is laid out like any other
    // item and reserves space even while closed. Every title is a literal — LogosDialog renders
    // `title` as AutoText and a wallet name is user input.
    LogosDialog {
        id: openWalletSheet
        objectName: "openWalletSheet"
        // A literal title: LogosDialog renders it as AutoText and a wallet name is user input (ADR-0006).
        title: "Open wallet"
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 480)
        onOpened: { root.sheetError = ""; openPw.forceActiveFocus() }
        onClosed: {
            openPw.text = ""; root.openTarget = ""; root.sheetError = ""; if (root.sheetJob === "open") root.sheetJob = ""
            // Through intents_module the backend waits on the person: closed without an open is a no.
            if (root.backendUnlockRequest !== "") backend.dismissUnlock(root.backendUnlockRequest)
        }
        contentItem: ColumnLayout {
            spacing: 8
            LogosText { objectName: "unlockAskedLine"; visible: root.unlockPending; wrapMode: Text.Wrap; Layout.fillWidth: true
                        text: "Another app asked to unlock this wallet." }
            LogosText { objectName: "openWalletName"; visible: root.openTarget !== ""; textFormat: Text.PlainText
                        font.pixelSize: 16; font.weight: Theme.typography.weightBold; Layout.fillWidth: true; elide: Text.ElideRight
                        text: root.openTarget }
            // Only when no wallet was picked: a driver, or opening by name.
            LogosTextField { id: openNameField; objectName: "openNameField"; visible: root.openTarget === ""
                             placeholderText: "Wallet name"; Layout.fillWidth: true }
            LogosTextField {
                id: openPw; enabled: root.sheetJob === ""; objectName: "openPasswordField"; placeholderText: "Password (empty if it has none)"
                echoMode: TextInput.Password; Layout.fillWidth: true
                // `accepted` belongs to the inner TextInput: LogosTextField is a Control
                // wrapping one, not a TextField, and assigning onAccepted on the control
                // is a COMPILE error — which takes the whole view down, not just this
                // field. Same reason passwordMaskDelay is set through `textInput`.
                Component.onCompleted: textInput.passwordMaskDelay = 0
                Connections {
                    target: openPw.textInput
                    function onAccepted() { if (openButton.enabled) openButton.clicked() }
                }
            }
            LogosText { objectName: "openSheetError"; visible: text !== ""; Layout.fillWidth: true; wrapMode: Text.Wrap
                        textFormat: Text.PlainText; color: Theme.palette.error; text: root.sheetError }
        }
        rightActions: [
            LogosButton { objectName: "openCancelButton"; text: "Cancel"; enabled: root.sheetJob === ""; onClicked: openWalletSheet.close() },
            LogosButton {
                id: openButton
                objectName: "openButton"; text: root.sheetJob === "open" ? "Opening…" : "Open"
                variant: LogosButton.Variant.Primary
                enabled: root.ready && !root.busy && root.sheetJob === "" && openNameField.text !== ""
                onClicked: {
                    var n = openNameField.text, pw = openPw.text
                    root.startSheetJob("open", function () { backend.openWallet(n, pw) })
                }
            }
        ]
    }

    // Your addresses (ADR-0009): newest first, New address, labels edited in their row, picking one selects it.
    LogosDialog {
        id: manageAddressesSheet
        objectName: "manageAddressesSheet"
        title: "Your addresses"
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 620)
        height: Math.min(parent.height - 40, implicitHeight)
        onClosed: { root.labelIndex = -1; newAddressRow.visible = false }
        contentItem: ScrollView {
            id: addressesScroll
            clip: true
            contentWidth: availableWidth
            implicitHeight: addressesCol.implicitHeight
            ColumnLayout {
                id: addressesCol
                width: addressesScroll.availableWidth - addressesScroll.effectiveScrollBarWidth
                spacing: Theme.spacing.small
                    // ---- your addresses ----
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Theme.spacing.small
                LogosText { Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.palette.textSecondary
                            font.pixelSize: Theme.typography.secondaryText
                            text: "Tap one to receive on it. Give each payer their own; they all arrive in this wallet." }
                LogosButton { objectName: "newAddressButton"; text: "New address"; enabled: !root.creatingAddress
                              onClicked: { root.labelIndex = -1; subLabel.text = ""; newAddressRow.visible = !newAddressRow.visible; if (newAddressRow.visible) subLabel.forceActiveFocus() } }
            }
            // Who the address is for. Creating takes a few seconds: it says so, then the new address
            // shows at the top of the list, selected.
            RowLayout {
                id: newAddressRow
                objectName: "newAddressRow"
                visible: false
                Layout.fillWidth: true
                LogosTextField { id: subLabel; objectName: "newAddressLabelField"; placeholderText: "Who is it for? (optional)"
                                 Layout.fillWidth: true; enabled: !root.creatingAddress }
                LogosButton { objectName: "createAddressButton"; text: root.creatingAddress ? "Creating…" : "Create"
                              variant: LogosButton.Variant.Primary; enabled: !root.creatingAddress
                              onClicked: root.createAddress(subLabel.text) }
            }
            RowLayout {
                objectName: "creatingAddressLine"
                visible: root.creatingAddress
                Layout.fillWidth: true
                spacing: Theme.spacing.small
                LogosSpinner { implicitWidth: 14; implicitHeight: 14; running: visible }
                LogosText { color: Theme.palette.textSecondary; text: "Creating a new address. It takes a few seconds." }
            }
            Repeater {
                objectName: "subaddressList"
                model: root.receiveRows
                delegate: Rectangle {
                    id: subItem
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    implicitHeight: subCol.implicitHeight + 10
                    color: modelData.index === root.selectedIndex ? Theme.palette.surface : "transparent"
                    radius: 4
                    readonly property string app: root.appLabel(modelData.label)
                    readonly property bool editing: root.labelIndex === modelData.index
                    readonly property bool saving: root.savingLabelIndex === modelData.index
                    TapHandler { enabled: !subItem.editing; onTapped: { backend.selectSubaddress(subItem.modelData.index); manageAddressesSheet.close() } }
                    ColumnLayout {
                        id: subCol
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 6; anchors.rightMargin: 2
                        spacing: 4
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    // Another app's label shows that app by name, then what it wrote.
                                    LogosBadge { visible: subItem.app !== ""; text: root.appName(subItem.app); color: Theme.palette.textSecondary }
                                    LogosText { textFormat: Text.PlainText; Layout.fillWidth: true; elide: Text.ElideRight
                                                font.weight: subItem.modelData.index === root.selectedIndex ? Theme.typography.weightBold : Theme.typography.weightRegular
                                                // Beside the app's badge, only what the app wrote.
                                                text: (subItem.app !== "" ? root.labelRest(subItem.modelData.label) : root.addressTitle(subItem.modelData))
                                                      + (root.usedSubaddresses[subItem.modelData.index] ? " · received" : "")
                                                      + (subItem.modelData.index === root.justCreated ? " · new" : "") }
                                    LogosSpinner { visible: subItem.saving; implicitWidth: 12; implicitHeight: 12; running: visible }
                                }
                                LogosText { textFormat: Text.PlainText; font.pixelSize: 11; Layout.fillWidth: true; color: Theme.palette.textTertiary
                                            elide: Text.ElideMiddle; text: subItem.modelData.address }
                            }
                            LogosCopyButton { value: subItem.modelData.address; Accessible.name: "Copy address " + subItem.modelData.index }
                            LogosLink { visible: !subItem.editing && !subItem.saving; text: "Label"; underline: false
                                        Accessible.name: "Edit label of address " + subItem.modelData.index
                                        onActivated: { newAddressRow.visible = false; root.labelIndex = subItem.modelData.index; root.labelDraft = subItem.modelData.label || "" } }
                        }
                        // Editing a label happens in its row, where the person is looking (ADR-0009).
                        RowLayout {
                            objectName: "labelEditor"
                            visible: subItem.editing
                            Layout.fillWidth: true
                            spacing: 6
                            LogosTextField { objectName: "labelField"; text: root.labelDraft; Layout.fillWidth: true
                                             onTextChanged: root.labelDraft = text }
                            LogosButton { objectName: "saveLabelButton"; text: "Save"; variant: LogosButton.Variant.Primary
                                          onClicked: root.saveLabel(subItem.modelData.index, root.labelDraft) }
                            LogosButton { text: "Cancel"; onClicked: root.labelIndex = -1 }
                        }
                    }
                }
            }
            }
        }
        rightActions: [ LogosButton { objectName: "manageAddressesDone"; text: "Done"; onClicked: manageAddressesSheet.close() } ]
    }

    // Change password (ADR-0014): a sheet, waits for its job, shows a failure in itself (ADR-0013).
    LogosDialog {
        id: passwordSheet
        objectName: "passwordSheet"
        title: "Change password"
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 480)
        onOpened: { oldPw.text = ""; newPw.text = ""; newPw2.text = ""; root.sheetError = ""; oldPw.forceActiveFocus() }
        onClosed: { oldPw.text = ""; newPw.text = ""; newPw2.text = ""; root.sheetError = ""; if (root.sheetJob === "change password") root.sheetJob = "" }
        contentItem: ColumnLayout {
            spacing: 8
            LogosTextField { id: oldPw; enabled: root.sheetJob === ""; objectName: "oldPasswordField"; placeholderText: "Current password"; echoMode: TextInput.Password; Layout.fillWidth: true; Component.onCompleted: textInput.passwordMaskDelay = 0 }
            LogosTextField { id: newPw; enabled: root.sheetJob === ""; objectName: "newPasswordField"; placeholderText: "New password"; echoMode: TextInput.Password; Layout.fillWidth: true; Component.onCompleted: textInput.passwordMaskDelay = 0 }
            LogosTextField { id: newPw2; enabled: root.sheetJob === ""; objectName: "newPasswordRepeatField"; placeholderText: "Repeat the new password"; echoMode: TextInput.Password; Layout.fillWidth: true; Component.onCompleted: textInput.passwordMaskDelay = 0 }
            LogosText { visible: newPw2.text !== "" && newPw.text !== newPw2.text; text: "The new passwords don't match."; color: Theme.palette.error }
            LogosText { objectName: "passwordSheetError"; visible: text !== ""; Layout.fillWidth: true; wrapMode: Text.Wrap
                        textFormat: Text.PlainText; color: Theme.palette.error; text: root.sheetError }
        }
        rightActions: [
            LogosButton { text: "Cancel"; enabled: root.sheetJob === ""; onClicked: passwordSheet.close() },
            LogosButton {
                objectName: "changePasswordButton"
                text: root.sheetJob === "change password" ? "Changing…" : "Change"
                variant: LogosButton.Variant.Primary
                enabled: !root.busy && root.sheetJob === "" && oldPw.text !== "" && newPw.text !== "" && newPw.text === newPw2.text
                onClicked: {
                    var o = oldPw.text, n = newPw.text
                    root.startSheetJob("change password", function () { backend.changePassword(o, n) })
                }
            }
        ]
    }

    // Recovery phrase and keys (ADR-0014): typed and shown here only; closing the sheet forgets both.
    LogosDialog {
        id: secretsSheet
        objectName: "secretsSheet"
        title: "Recovery phrase and keys"
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 560)
        onOpened: { revealPw.text = ""; root.secretsError = ""; root.hideSecret(); revealPw.forceActiveFocus() }
        onClosed: { revealPw.text = ""; root.secretsError = ""; root.hideSecret() }
        contentItem: ColumnLayout {
            spacing: 8
            LogosText { Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.palette.textSecondary
                        text: "Anyone with the recovery phrase can spend this wallet's money; anyone with the view key can see its payments. Show them only where nobody can see your screen." }
            LogosTextField { id: revealPw; objectName: "revealPasswordField"; visible: root.shownSecret === ""
                             placeholderText: "Wallet password"; echoMode: TextInput.Password; Layout.fillWidth: true; Component.onCompleted: textInput.passwordMaskDelay = 0 }
            LogosText { objectName: "secretsError"; visible: text !== ""; Layout.fillWidth: true; wrapMode: Text.Wrap
                        textFormat: Text.PlainText; color: Theme.palette.error; text: root.secretsError }
            ColumnLayout {
                visible: root.shownSecret !== ""
                Layout.fillWidth: true
                spacing: 6
                LogosText { font.weight: Theme.typography.weightBold
                            text: root.secretKind === "mnemonic seed" ? "Your recovery phrase" : "Your view key" }
                TextEdit { objectName: "secretText"; text: root.shownSecret; readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap
                           Layout.fillWidth: true; color: Theme.palette.text; font.family: Theme.typography.mono }
                LogosText { Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.palette.warning; font.pixelSize: Theme.typography.secondaryText
                            text: "Write it down and keep it safe. It isn't kept on screen: closing this hides it." }
            }
        }
        rightActions: [
            LogosButton { objectName: "copySecretButton"; visible: root.shownSecret !== ""; text: "Copy"
                          onClicked: root.copyText(root.secretKind === "mnemonic seed" ? "Recovery phrase" : "View key", root.shownSecret) },
            LogosButton { objectName: "revealViewKeyButton"; visible: root.shownSecret === ""; text: "Show view key"
                          variant: root.viewOnly ? LogosButton.Variant.Primary : LogosButton.Variant.Secondary
                          enabled: revealPw.text !== ""; onClicked: root.reveal("secret view key") },
            LogosButton { objectName: "revealSeedButton"; visible: root.shownSecret === "" && !root.viewOnly; text: "Show recovery phrase"
                          variant: LogosButton.Variant.Primary
                          enabled: revealPw.text !== ""; onClicked: root.reveal("mnemonic seed") },
            LogosButton { objectName: "secretsDone"; visible: root.shownSecret !== ""; text: "Done"; variant: LogosButton.Variant.Primary
                          onClicked: secretsSheet.close() }
        ]
    }

    // Forget a wallet (ADR-0015): deleted for good, so the warning says what is lost and asks for the
    // wallet's name typed back before the button wakes up.
    LogosWarningDialog {
        id: forgetSheet
        objectName: "forgetSheet"
        title: "Forget this wallet?"
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 480)
        accentColor: Theme.palette.error
        onOpened: { forgetConfirm.text = ""; root.sheetError = "" }
        onClosed: { forgetConfirm.text = ""; root.sheetError = ""; root.forgetTarget = ""; if (root.sheetJob === "forget") root.sheetJob = "" }
        contentItem: ColumnLayout {
            spacing: 8
            LogosText { Layout.fillWidth: true; wrapMode: Text.Wrap; textFormat: Text.PlainText
                        text: "“" + root.forgetTarget + "” and its keys are deleted from this computer, for good. This can't be undone." }
            LogosText { Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.palette.textSecondary
                        text: "Its money stays on the chain. Without the recovery phrase nobody can reach it again, you included: "
                              + "make sure you have the 25 words before you go on." }
            LogosText { Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.palette.textSecondary
                        textFormat: Text.PlainText; text: "Type “" + root.forgetTarget + "” to confirm." }
            LogosTextField { id: forgetConfirm; objectName: "forgetConfirmField"; Layout.fillWidth: true; placeholderText: "Wallet name" }
            LogosText { objectName: "forgetSheetError"; visible: text !== ""; Layout.fillWidth: true; wrapMode: Text.Wrap
                        textFormat: Text.PlainText; color: Theme.palette.error; text: root.sheetError }
        }
        rightActions: [
            LogosButton { text: "Cancel"; enabled: root.sheetJob === ""; onClicked: forgetSheet.close() },
            LogosButton {
                objectName: "forgetWalletButton"
                text: root.sheetJob === "forget" ? "Forgetting…" : "Forget wallet"
                variant: LogosButton.Variant.Primary
                enabled: root.canForget && root.sheetJob === "" && root.forgetTarget !== "" && forgetConfirm.text === root.forgetTarget
                onClicked: { var n = root.forgetTarget; root.startSheetJob("forget", function () { backend.forgetWallet(n) }) }
            }
        ]
    }

    // One way in to a new wallet (ADR-0006): create, or restore from a phrase or from keys.
    LogosDialog {
        id: addWalletSheet
        objectName: "addWalletSheet"
        title: "Add a wallet"
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 480)
        component AddOption: LogosFrame {
            id: addOption
            property string name: ""
            property string label: ""
            property string detail: ""
            signal chosen()
            Layout.fillWidth: true
            enabled: root.ready && !root.busy && !root.nodeSetupNeeded
            contentItem: RowLayout {
                spacing: Theme.spacing.small
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    LogosText { text: addOption.label; font.weight: Theme.typography.weightBold }
                    LogosText { text: addOption.detail; Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.palette.textSecondary
                                font.pixelSize: Theme.typography.secondaryText }
                }
                LogosButton { objectName: addOption.name; text: "Choose"; enabled: addOption.enabled
                              onClicked: addOption.chosen() }
            }
        }
        contentItem: ColumnLayout {
            spacing: Theme.spacing.small
            AddOption { name: "newWalletButton"; label: "Create a new wallet"; detail: "A new recovery phrase, shown once for you to write down."
                        onChosen: { addWalletSheet.close(); createSheet.open() } }
            AddOption { name: "restoreSeedOpen"; label: "Restore from a recovery phrase"; detail: "The 25 words of a Monero wallet you have."
                        onChosen: { addWalletSheet.close(); seedSheet.open() } }
            AddOption { name: "restoreKeysOpen"; label: "Restore from keys"; detail: "Its address and view key; add the spend key to send, leave it out for view-only."
                        onChosen: { addWalletSheet.close(); keysSheet.open() } }
        }
    }

    LogosDialog {
        id: createSheet
        objectName: "createWalletSheet"
        title: "Create a wallet"
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 620)
        onOpened: { cName.text = ""; cLabel.text = ""; cPw.text = ""; cPw2.text = ""; root.sheetError = "" }
        onClosed: { cPw.text = ""; cPw2.text = ""; root.sheetError = ""; if (root.sheetJob === "create") root.sheetJob = "" }
        contentItem: ColumnLayout {
            spacing: 8
            LogosTextField { id: cName; objectName: "createNameField"; placeholderText: "Wallet name"; Layout.fillWidth: true }
            LogosTextField { id: cLabel; objectName: "createLabelField"; placeholderText: "Description (optional)"; Layout.fillWidth: true }
            LogosText { Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.palette.textTertiary; font.pixelSize: Theme.typography.secondaryText
                        text: "Shown under the wallet's name in your list, e.g. “Savings” or “Shop till”. Only on this computer." }
            LogosTextField { id: cPw; enabled: root.sheetJob === ""; objectName: "createPasswordField"; placeholderText: "Add a strong password"; echoMode: TextInput.Password; Layout.fillWidth: true; Component.onCompleted: textInput.passwordMaskDelay = 0 }
            LogosTextField { id: cPw2; enabled: root.sheetJob === ""; placeholderText: "Repeat password"; echoMode: TextInput.Password; Layout.fillWidth: true; Component.onCompleted: textInput.passwordMaskDelay = 0 }
            LogosText { visible: cPw.text !== cPw2.text && cPw2.text !== ""; text: "Passwords do not match" }
            LogosButton {
                objectName: "createButton"; text: root.sheetJob === "create" ? "Creating…" : "Create wallet"
                variant: LogosButton.Variant.Primary
                enabled: root.ready && !root.busy && root.sheetJob === "" && cName.text !== "" && cPw.text !== "" && cPw.text === cPw2.text
                onClicked: {
                    var n = cName.text, pw = cPw.text, l = cLabel.text
                    root.startSheetJob("create", function () { backend.createWallet(n, pw, l) })
                }
            }
            LogosText { objectName: "createSheetError"; visible: text !== ""; Layout.fillWidth: true; wrapMode: Text.Wrap
                        textFormat: Text.PlainText; color: Theme.palette.error; text: root.sheetError }
            LogosText { wrapMode: Text.Wrap; Layout.fillWidth: true; color: Theme.palette.textSecondary
                        text: "The wallet opens once it is created. Write down your mnemonic seed and keep it safe — "
                              + "Settings › Show seed & keys, behind your password." }
        }
    }

    LogosDialog {
        id: seedSheet
        objectName: "restoreSeedSheet"
        title: "Restore from a recovery phrase"
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 620)
        onOpened: root.sheetError = ""
        onClosed: { rSeed.text = ""; rPw.text = ""; root.sheetError = ""; if (root.sheetJob === "restore") root.sheetJob = "" }
        contentItem: ColumnLayout {
            spacing: 8
            LogosTextField { id: rName; placeholderText: "Wallet name"; Layout.fillWidth: true }
            // LogosTextArea sets placeholderTextColor from the theme; the raw TextArea
            // left the 25-word prompt unreadable on the dark background.
            LogosTextArea { id: rSeed; objectName: "seedField"; placeholderText: "25-word mnemonic seed"; Layout.fillWidth: true; Layout.preferredHeight: 90 }
            LogosTextField { id: rHeight; placeholderText: "Restore height (block number; 0 scans from genesis — hours)"; Layout.fillWidth: true; validator: IntValidator { bottom: 0 } }
            LogosTextField { id: rPw; enabled: root.sheetJob === ""; placeholderText: "New wallet password"; echoMode: TextInput.Password; Layout.fillWidth: true; Component.onCompleted: textInput.passwordMaskDelay = 0 }
            LogosButton {
                objectName: "restoreSeedButton"
                text: root.sheetJob === "restore" ? "Restoring…" : "Restore"
                variant: LogosButton.Variant.Primary
                enabled: root.ready && !root.busy && root.sheetJob === "" && rName.text !== "" && rSeed.text.trim().split(/\s+/).length === 25 && rPw.text !== ""
                onClicked: {
                    var n = rName.text, pw = rPw.text, sd = rSeed.text.trim(), h = parseInt(rHeight.text || "0")
                    root.startSheetJob("restore", function () { backend.restoreFromSeed(n, pw, sd, h, "") })
                }
            }
            LogosText { objectName: "seedSheetError"; visible: text !== ""; Layout.fillWidth: true; wrapMode: Text.Wrap
                        textFormat: Text.PlainText; color: Theme.palette.error; text: root.sheetError }
        }
    }

    LogosDialog {
        id: keysSheet
        objectName: "restoreKeysSheet"
        title: "Restore from keys"
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 620)
        onOpened: root.sheetError = ""
        onClosed: { kView.text = ""; kSpend.text = ""; kPw.text = ""; root.sheetError = ""; if (root.sheetJob === "restore") root.sheetJob = "" }
        contentItem: ColumnLayout {
            spacing: 8
            LogosTextField { id: kName; placeholderText: "Wallet name"; Layout.fillWidth: true }
            LogosTextField { id: kAddr; placeholderText: "Primary address"; Layout.fillWidth: true }
            LogosTextField { id: kView; placeholderText: "Private view key"; Layout.fillWidth: true }
            LogosTextField { id: kSpend; placeholderText: "Private spend key (leave empty for a view-only wallet)"; Layout.fillWidth: true }
            LogosTextField { id: kHeight; placeholderText: "Restore height"; Layout.fillWidth: true; validator: IntValidator { bottom: 0 } }
            LogosTextField { id: kPw; enabled: root.sheetJob === ""; placeholderText: "New wallet password"; echoMode: TextInput.Password; Layout.fillWidth: true; Component.onCompleted: textInput.passwordMaskDelay = 0 }
            LogosButton {
                objectName: "restoreKeysButton"
                text: root.sheetJob === "restore" ? "Restoring…" : (kSpend.text === "" ? "Restore view-only wallet" : "Restore wallet")
                variant: LogosButton.Variant.Primary
                enabled: root.ready && !root.busy && root.sheetJob === "" && kName.text !== "" && kAddr.text !== "" && kView.text !== "" && kPw.text !== ""
                onClicked: {
                    var n = kName.text, pw = kPw.text, a = kAddr.text, vk = kView.text, sk = kSpend.text, h = parseInt(kHeight.text || "0")
                    root.startSheetJob("restore", function () { backend.restoreFromKeys(n, pw, a, vk, sk, h, "") })
                }
            }
            LogosText { objectName: "keysSheetError"; visible: text !== ""; Layout.fillWidth: true; wrapMode: Text.Wrap
                        textFormat: Text.PlainText; color: Theme.palette.error; text: root.sheetError }
        }
    }

    // Which Tor, wherever the choice above it uses Tor: the one that comes with Logos, or your own.
    // The stored record's two addresses, for Settings.
    component StoredAddresses: GridLayout {
        property string prefix: ""
        columns: 2; columnSpacing: 10; rowSpacing: 6
        Layout.fillWidth: true
        LogosText { text: "Direct address"; color: Theme.palette.textSecondary }
        LogosText { objectName: parent.prefix + "Url"; Layout.fillWidth: true; Layout.preferredWidth: 1; wrapMode: Text.WrapAnywhere; textFormat: Text.PlainText
                    color: Theme.palette.textSecondary; text: root.nodeCfg.url || "—" }
        LogosText { text: "Address over Tor"; color: Theme.palette.textSecondary }
        LogosText { objectName: parent.prefix + "Onion"; Layout.fillWidth: true; Layout.preferredWidth: 1; wrapMode: Text.WrapAnywhere; textFormat: Text.PlainText
                    color: Theme.palette.textSecondary; text: root.nodeCfg.onionUrl || "—" }
    }

    component WhichTor: ColumnLayout {
        id: which
        property string prefix: ""
        // The sheet edits the draft; Settings passes the stored choice, read-only.
        property bool readOnly: false
        property string choice: root.ndWhichTor
        property string proxy: root.ndProxyText
        // Your own Tor is for people who run one: shown once asked for, or when it is the choice (ADR-0011).
        property bool advanced: false
        Layout.fillWidth: true
        spacing: Theme.spacing.tiny
        LogosText { text: "Which Tor"; font.weight: Theme.typography.weightBold }
        // A Flow: the radio, its state chip and Manage Tor wrap on a phone instead of widening the page.
        Flow {
            Layout.fillWidth: true
            spacing: Theme.spacing.small
            LogosRadioButton { objectName: which.prefix + "BuiltInTor"; checkable: false; checked: which.choice === "tor"; enabled: !which.readOnly
                               text: "The Tor that comes with Logos"; onClicked: root.ndWhichTor = "tor" }
            LogosBadge { objectName: which.prefix + "TorChip"; visible: which.choice === "tor" && root.torView !== null
                         text: root.torChipText(); color: root.torChipColor() }
            LogosLink { objectName: which.prefix + "ManageTor"; visible: which.choice === "tor"; text: "Manage Tor…"; underline: false
                        onActivated: root.manageTor() }
        }
        LogosLink { objectName: which.prefix + "AdvancedTor"; visible: !which.readOnly && which.choice === "tor" && !which.advanced
                    text: "Use your own Tor instead…"; underline: false; onActivated: which.advanced = true }
        LogosRadioButton { objectName: which.prefix + "OwnTor"; checkable: false; checked: which.choice === "own"; enabled: !which.readOnly
                           visible: which.readOnly ? which.choice === "own" : (which.advanced || which.choice === "own")
                           text: "Your own Tor"; onClicked: root.ndWhichTor = "own" }
        LogosTextField { objectName: which.prefix + "ProxyField"; visible: which.choice === "own" && !which.readOnly; Layout.fillWidth: true
                         Layout.leftMargin: Theme.spacing.xlarge + Theme.spacing.small
                         placeholderText: "Its SOCKS address, e.g. socks5h://127.0.0.1:9050"
                         text: which.proxy; onTextChanged: if (!which.readOnly) root.ndProxyText = text }
        LogosText { objectName: which.prefix + "ProxyText"; visible: which.choice === "own" && which.readOnly; Layout.fillWidth: true
                    Layout.leftMargin: Theme.spacing.xlarge + Theme.spacing.small; textFormat: Text.PlainText
                    wrapMode: Text.WrapAnywhere; color: Theme.palette.textSecondary; text: which.proxy }
        LogosText { objectName: which.prefix + "TorNote"; visible: text !== ""; Layout.fillWidth: true; wrapMode: Text.Wrap
                    textFormat: Text.PlainText; color: Theme.palette.error; text: root.torNote }
    }

    LogosDialog {
        id: nodeSheet
        objectName: "nodeSheet"
        title: "Network"
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 720)
        height: Math.min(parent.height - 40, implicitHeight)
        onOpened: {
            root.resetNodeForm()
            backend.refreshLocalNode()
        }
        // One decision, top to bottom: your own node or public sources, and under each only what it uses.
        // Done stays in view below the scrolling part.
        contentItem: ColumnLayout {
            spacing: Theme.spacing.small
            ScrollView {
                id: nodeScroll
                objectName: "nodeScroll"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredHeight: nodeForm.implicitHeight
                clip: true
                contentWidth: availableWidth
                ColumnLayout {
                    // Less the bar: it is drawn over the content and would take clicks meant for the right edge.
                    id: nodeForm
                    // Named so a test can assert REACHABILITY: findByProperty ignores visibility, so the
                    // fields alone would pass even with this sheet hidden behind an open wallet.
                    objectName: "walletsNodePage"
                    width: nodeScroll.availableWidth - nodeScroll.effectiveScrollBarWidth
                    spacing: Theme.spacing.small
                    readonly property int indent: Theme.spacing.xlarge + Theme.spacing.small

                    // The network is picked here now, behind the chip (ADR-0002): only while no wallet is open.
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.spacing.small
                        LogosText { text: "Network"; font.pixelSize: 16; font.weight: Theme.typography.weightBold }
                        Item { Layout.fillWidth: true }
                        LogosComboBox {
                            id: networkPicker
                            objectName: "networkPicker"
                            readonly property int shownIndex: Math.max(0, (root.networks.networks || []).indexOf(root.displayedNetwork))
                            enabled: root.canPickNetwork
                            model: root.networks.networks || []
                            placeholderText: root.displayedNetwork || "—"
                            textColor: root.displayedNetwork === "mainnet" ? Theme.palette.success : Theme.palette.accentOrange
                            // Set, not bound: a new model and a pick both reset currentIndex. A refused switch shows the network in use.
                            function showNetwork() { currentIndex = shownIndex }
                            onModelChanged: Qt.callLater(showNetwork)
                            onShownIndexChanged: Qt.callLater(showNetwork)
                            Component.onCompleted: showNetwork()
                            onActivated: function (index) {
                                root.selectNetwork(textAt(index))
                                Qt.callLater(showNetwork)
                            }
                        }
                    }
                    LogosText { objectName: "networkHint"; Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.palette.textTertiary
                                font.pixelSize: Theme.typography.secondaryText
                                text: root.walletOpen ? "Close the wallet to change the network or where it gets the chain."
                                      : root.displayedNetwork === "mainnet" ? "Mainnet: real money." : "A test network: its coins have no value." }
                    // An install from before Use Tor for connected directly; say it once, with the way out (ADR-0003).
                    LogosNotice {
                        objectName: "upgradedDirectNotice"
                        Layout.fillWidth: true
                        shown: root.upgradedDirect && !root.torUseLocked
                        title: "This wallet connected directly so far"
                        message: "Public nodes could see your IP address with your payments. Recommended: Tor for anything that identifies you."
                        actions: [ LogosButton { objectName: "upgradedUseRecommended"; text: "Use Tor for what identifies you"
                                                 variant: LogosButton.Variant.Primary; enabled: root.ready && !root.torUseSending
                                                 onClicked: root.useRecommended() } ]
                    }
                    LogosText { text: "Where the wallet gets Monero's chain"; font.pixelSize: 16; font.weight: Theme.typography.weightBold
                                Layout.topMargin: Theme.spacing.small }
                    LogosText { objectName: "nodeNetworkLine"; textFormat: Text.PlainText; wrapMode: Text.Wrap; Layout.fillWidth: true
                                color: Theme.palette.textSecondary; text: root.torUseNetworkLine() }
                    LogosText { objectName: "torUseIntro"; Layout.fillWidth: true; wrapMode: Text.Wrap
                                color: Theme.palette.textSecondary; text: root.torUseIntro }
                    LogosNotice {
                        objectName: "nodeSetupSheetNotice"
                        Layout.fillWidth: true
                        shown: root.nodeSetupNeeded
                        title: "Not saved for " + (root.torUseNetwork || "this network") + " yet"
                        message: "Wallets open on " + (root.torUseNetwork || "this network") + " once you save. Check where the "
                                 + "wallet gets the chain and what to use Tor for, then press Save."
                    }
                    LogosText { objectName: "torUseLocked"; visible: root.torUseLocked; Layout.fillWidth: true; wrapMode: Text.Wrap
                                color: Theme.palette.textSecondary; text: "Close the wallet to change this." }

                    ColumnLayout {
                        Layout.fillWidth: true
                        enabled: root.ready && !root.torUseLocked
                        spacing: Theme.spacing.small

                        RowLayout {
                            spacing: Theme.spacing.small
                            LogosRadioButton { objectName: "sourceOwn"; checkable: false; checked: root.ndSource === "own"; text: "Your own node"
                                               onClicked: root.chooseNodeSource("own") }
                            LogosText { text: "· the most private"; color: Theme.palette.textTertiary }
                            ChoiceInfo { objectName: "ownNodeInfo"; title: "Your own node"; lines: [{ name: "ownNodeNote", text: root.ownNodeNote }] }
                            Item { Layout.fillWidth: true }
                        }
                        LogosText { Layout.fillWidth: true; Layout.leftMargin: nodeForm.indent; wrapMode: Text.Wrap
                                    color: Theme.palette.textSecondary; text: root.ownNodeSummary }
                        ColumnLayout {
                            objectName: "ownNodeOption"
                            visible: root.ndSource === "own"
                            Layout.fillWidth: true
                            Layout.leftMargin: nodeForm.indent
                            spacing: Theme.spacing.small
                            RowLayout {
                                spacing: Theme.spacing.small
                                LogosRadioButton { objectName: "ownInLogos"; checkable: false; checked: root.ndOwnKind === "logos"; text: "In Logos"
                                                   enabled: root.localOffered; onClicked: root.chooseNodeSource("own", "logos") }
                                LogosBadge { objectName: "ownInLogosState"; visible: root.localNode.available === true
                                             text: ((root.localNode.status || {}).state || "unknown")
                                             color: ((root.localNode.status || {}).state === "running") ? Theme.palette.success : Theme.palette.warning }
                            }
                            ColumnLayout {
                                objectName: "localNodePane"
                                // Shown without a node too: Open Monero Node is how to get one.
                                visible: root.ndOwnKind === "logos" || !root.localOffered
                                Layout.fillWidth: true
                                Layout.leftMargin: nodeForm.indent
                                spacing: Theme.spacing.tiny
                                LogosText { objectName: "localNodeState"; textFormat: Text.PlainText; wrapMode: Text.Wrap; Layout.fillWidth: true
                                            color: Theme.palette.textSecondary; text: root.localNodeLine() }
                                LogosText { objectName: "localNodeAddress"; visible: !!root.localNode.rpcUrl; textFormat: Text.PlainText
                                            wrapMode: Text.WrapAnywhere; Layout.fillWidth: true; color: Theme.palette.textSecondary
                                            text: "Address: " + (root.localNode.rpcUrl || "") }
                                RowLayout {
                                    LogosButton { objectName: "manageLocalNodeButton"; text: "Open Monero Node…"; onClicked: root.manageLocalNode() }
                                    Item { Layout.fillWidth: true }
                                }
                                LogosText { objectName: "nodeIntentNote"; visible: text !== ""; textFormat: Text.PlainText; wrapMode: Text.Wrap
                                            Layout.fillWidth: true; color: Theme.palette.error; text: root.nodeIntentNote }
                                LogosText { objectName: "ownNodePeers"; visible: root.ndOwnKind === "logos"; Layout.fillWidth: true
                                            wrapMode: Text.Wrap; color: Theme.palette.textTertiary
                                            text: "The wallet's connection never leaves this computer. The node's own connections to its peers "
                                                  + "are set in the Monero Node app, which can send them through a proxy." }
                                // Follows the node while the user starts it elsewhere. Only while it is there to ask:
                                // an absent module costs 1.5 s per read.
                                Timer { interval: 3000; repeat: true
                                        running: nodeSheet.opened && root.ndMode === "local" && root.localNode.available === true
                                        onTriggered: backend.refreshLocalNode() }
                            }

                            LogosRadioButton { objectName: "ownAtAddress"; checkable: false; checked: root.ndOwnKind === "address"; text: "At an address"
                                               onClicked: root.chooseNodeSource("own", "address") }
                            ColumnLayout {
                                objectName: "ownAddressPane"
                                visible: root.ndOwnKind === "address"
                                Layout.fillWidth: true
                                Layout.leftMargin: nodeForm.indent
                                spacing: Theme.spacing.tiny
                                LogosText { text: "A node you run elsewhere."; color: Theme.palette.textSecondary }
                                LogosTextField { id: ndOwnAddr; objectName: "ownAddressField"; Layout.fillWidth: true
                                                 placeholderText: "http(s)://host:port, e.g. http://192.168.1.10:18081" }
                                LogosText { objectName: "ownRouteLine"; visible: text !== ""; Layout.fillWidth: true; wrapMode: Text.Wrap
                                            color: Theme.palette.textSecondary
                                            text: root.ndOwnAddressKind === "lan" ? "Reached directly. Tor can't reach your network."
                                                  : root.ndOwnAddressKind === "onion" ? "Always reached through Tor." : "" }
                                LogosSwitch { objectName: "ownTorSwitch"; visible: root.ndOwnAddressKind === "internet"; text: "Reach it through Tor"
                                              checkable: false; checked: root.ndOwnTor; onClicked: root.ndOwnTor = !root.ndOwnTor }
                                LogosText { objectName: "ownTorSwitchNote"; visible: root.ndOwnAddressKind === "internet"; Layout.fillWidth: true
                                            wrapMode: Text.Wrap; color: Theme.palette.textTertiary
                                            text: "Otherwise its network sees this computer reaching your node." }
                                WhichTor { prefix: "own"; visible: root.ndUsesTor }
                                GridLayout {
                                    columns: 2; columnSpacing: 10; rowSpacing: 6
                                    Layout.fillWidth: true
                                    LogosText { text: "Login"; color: Theme.palette.textSecondary }
                                    LogosTextField { id: ndUser; objectName: "nodeUserField"; Layout.fillWidth: true; placeholderText: "Username (optional)" }
                                    LogosText { text: "Password"; color: Theme.palette.textSecondary }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        LogosTextField { id: ndPass; objectName: "nodePasswordField"; Layout.fillWidth: true
                                                    echoMode: TextInput.Password
                                                    Component.onCompleted: textInput.passwordMaskDelay = 0
                                                    // The armed Clear has to be VISIBLE.
                                                    placeholderText: root.clearNodePassword ? "will be CLEARED when you save"
                                                                     : (root.nodeCfg.hasPassword && root.nodeCfg.own === true ? "unchanged — type to replace" : "optional") }
                                        LogosButton { visible: !!root.nodeCfg.hasPassword && root.nodeCfg.own === true; text: "Clear stored"
                                                      onClicked: { ndPass.text = ""; root.clearNodePassword = true } }
                                    }
                                }
                                // LogosCheckbox, not CheckBox: the raw control colours its own label, and
                                // under the dark theme that is near-black on near-black.
                                LogosCheckbox { id: ndTrusted; objectName: "nodeTrustedBox"; text: "Trusted daemon"
                                                visible: root.isLoopback(ndOwnAddr.text) }
                            }
                            // Where payments go out, with your node stored. Stored at once, like Use Tor for.
                            ColumnLayout {
                                objectName: "localSendsPane"
                                visible: root.sendsShown
                                Layout.fillWidth: true
                                Layout.topMargin: Theme.spacing.small
                                spacing: Theme.spacing.tiny
                                LogosText { text: "Sending payments"; font.weight: Theme.typography.weightBold }
                                SendsOption { via: "servers"; label: "Through a public node, over Tor"; note: root.sendsServersNote }
                                LogosText { objectName: "localSendsServersLine"; visible: root.localSends === "servers"
                                            Layout.fillWidth: true; Layout.leftMargin: nodeForm.indent; wrapMode: Text.Wrap
                                            textFormat: Text.PlainText; color: Theme.palette.textTertiary
                                            text: root.sendNode.operator ? "Through " + root.sendNode.operator + "'s node, at its onion address."
                                                                         : "Through a public node, at its onion address." }
                                SendsOption { via: "node"; label: "Through your node"; note: root.sendsNodeNote }
                                LogosText { objectName: "localSendsNote"; visible: text !== ""; Layout.fillWidth: true; wrapMode: Text.Wrap
                                            textFormat: Text.PlainText; color: Theme.palette.error; text: root.sendsNote }
                            }
                        }

                        RowLayout {
                            Layout.topMargin: Theme.spacing.small
                            spacing: Theme.spacing.small
                            LogosRadioButton { objectName: "sourcePublic"; checkable: false; checked: root.ndSource === "public"; text: "Public sources"
                                               onClicked: root.chooseNodeSource("public") }
                            Item { Layout.fillWidth: true }
                        }
                        LogosText { Layout.fillWidth: true; Layout.leftMargin: nodeForm.indent; wrapMode: Text.Wrap
                                    color: Theme.palette.textSecondary; text: root.publicSummary }
                        ColumnLayout {
                            objectName: "publicSourcesOption"
                            visible: root.ndSource === "public"
                            Layout.fillWidth: true
                            Layout.leftMargin: nodeForm.indent
                            spacing: Theme.spacing.small

                            RowLayout {
                                spacing: Theme.spacing.small
                                LogosRadioButton { objectName: "publicPicked"; checkable: false; checked: root.ndPublicKind === "picked"
                                                   text: "A node picked for you"; onClicked: root.chooseNodeSource("public", "picked") }
                                ChoiceInfo { objectName: "publicPickedInfo"; title: "A node picked for you"
                                             lines: [{ name: "publicPickedNote", text: "The wallet's default for this network. On mainnet it moves to "
                                                       + "another of three operators' nodes when the one in use stops answering well." }] }
                            }
                            LogosRadioButton { objectName: "publicChosen"; checkable: false; checked: root.ndPublicKind === "chosen"
                                               text: "A node you choose"; onClicked: root.chooseNodeSource("public", "chosen") }
                            GridLayout {
                                objectName: "publicChosenPane"
                                visible: root.ndPublicKind === "chosen"
                                columns: 2; columnSpacing: 10; rowSpacing: 6
                                Layout.fillWidth: true
                                Layout.leftMargin: nodeForm.indent
                                LogosText { text: "Direct address"; color: Theme.palette.textSecondary }
                                LogosTextField { id: ndHost; objectName: "nodeHostField"; Layout.fillWidth: true
                                                 placeholderText: "http(s)://host:port, e.g. https://node2.monerodevs.org:38089" }
                                LogosText { text: "Address over Tor"; color: Theme.palette.textSecondary }
                                LogosTextField { id: ndOnion; objectName: "nodeOnionField"; Layout.fillWidth: true
                                                 placeholderText: "http://….onion:port (optional)" }
                                // With an address over Tor the pair is kept as a node you choose.
                                LogosText { objectName: "chosenLanNote"; visible: root.addressKind(ndHost.text) === "lan" && ndOnion.text.trim() === ""
                                            Layout.columnSpan: 2
                                            Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.palette.textTertiary
                                            text: "This address is on your network, so it is saved as your own node and reached directly." }
                            }

                            // Changed only while no wallet is open. Absent from an older node module.
                            ColumnLayout {
                                id: torUseSettings
                                objectName: "torUseSettings"
                                visible: root.torUse !== ""
                                Layout.fillWidth: true
                                Layout.topMargin: Theme.spacing.small
                                spacing: Theme.spacing.small
                                LogosText { text: "Use Tor for"; font.weight: Theme.typography.weightBold }
                                LogosText { Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.palette.textSecondary; text: root.torUseTorIntro }
                                Repeater {
                                    model: root.torUseModes
                                    TorUseOption {
                                        required property string modelData
                                        prefix: "torUse_"
                                        mode: modelData
                                        chosen: root.ndPublicKind === "chosen"
                                        checked: root.torUse === modelData
                                        choosable: root.ready && !root.torUseLocked && !root.torUseSending
                                        onPicked: {
                                            if (modelData === root.torUse) return
                                            root.torUseNote = ""
                                            root.setTorUse(modelData, function (e) {
                                                root.torUseNote = e
                                                if (e !== "") return
                                                root.torUseAnswered = true
                                                root.torUseSaved = "Saved for " + (root.torUseNetwork || "this network") + ". It applies when a wallet opens."
                                                torUseSavedTimer.restart()
                                            })
                                        }
                                    }
                                }
                                LogosText { objectName: "torUseEveryMode"; Layout.fillWidth: true; wrapMode: Text.Wrap; font.pixelSize: 12
                                            color: Theme.palette.textTertiary; text: root.torUseEveryMode }
                                LogosText { objectName: "torUseSavedLine"; visible: text !== ""; Layout.fillWidth: true; wrapMode: Text.Wrap
                                            textFormat: Text.PlainText; color: Theme.palette.success; text: root.torUseSaved }
                                LogosText { objectName: "torUseNote"; visible: text !== ""; Layout.fillWidth: true; wrapMode: Text.Wrap
                                            textFormat: Text.PlainText; color: Theme.palette.error; text: root.torUseNote }
                            }
                            WhichTor { prefix: "public"; visible: root.ndUsesTor }
                        }
                    }
                }
            }
            LogosText { objectName: "nodeSheetStatus"; textFormat: Text.PlainText; wrapMode: Text.Wrap
                        Layout.fillWidth: true; color: Theme.palette.textSecondary; text: root.plainNodeLine()
                        ToolTip.text: root.nodeLine(); ToolTip.visible: nodeStatusHover.hovered; ToolTip.delay: 400
                        HoverHandler { id: nodeStatusHover } }
            LogosText { objectName: "nodeSetupNote"; visible: text !== ""; Layout.fillWidth: true; wrapMode: Text.Wrap
                        textFormat: Text.PlainText; color: Theme.palette.error; text: root.nodeSetupNote }
        }
        // Done stores a changed choice, then closes, like the Bitcoin and Zcash sheets. On a
        // network's first visit, Save stores the checked choice; wallets open after it.
        rightActions: [ LogosButton {
            objectName: "saveNodeButton"
            text: !root.nodeSetupNeeded ? "Done" : root.torUseSending ? "Saving…" : "Save"
            variant: root.nodeSetupNeeded ? LogosButton.Variant.Primary : LogosButton.Variant.Secondary
            enabled: !root.torUseSending && (root.nodeSetupNeeded || root.nodeDraftChanged() ? root.nodeDraftReady() : true)
            onClicked: {
                if (root.nodeSetupNeeded) { root.saveNodeSetup(); return }
                if (root.nodeDraftChanged()) {
                    // A refused save shows on the Wallets screen's error line.
                    backend.saveNodeConfig(JSON.stringify(root.nodeDraft()))
                    root.nodeSavePending = true
                }
                nodeSheet.close()
            }
        } ]
    }

}
