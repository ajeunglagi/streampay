// StreamPay demo — plain JS + ethers v6, no build step.
// All reads go through the public Aevum testnet RPC. Writes need a wallet
// (window.ethereum) and only happen when the visitor clicks a button.

"use strict";

const RPC_URL = "https://rpc-test.qday.info";
const EXPLORER = "https://explorer-test.qday.info";
const CHAIN_ID = 44005;
const CHAIN_ID_HEX = "0xABE5";
const TUSD8 = "0x456569838f1d43009A91ebA4263147Afd7233483";
const PAYEE_REGISTRY = "0x8B9ab43DFBb7C3d81ef394BaCd04b069dc495ef6";
const STREAM_PAYROLL = "0x94Bf91201be38b6f8679feBE46da1cE44197Eced";
const MILESTONE_VESTING = "0x211f90F0CF3c8c6C71844C88d62Fd13438eb95c8";
const DECIMALS = 6;

// ABIs verified against src/*.sol (see report). Argument order matches the
// deployed contracts exactly.
const ERC20_ABI = [
  "function balanceOf(address account) view returns (uint256)",
  "function transfer(address to, uint256 amount) returns (bool)",
  "function transferFrom(address from, address to, uint256 amount) returns (bool)",
  "function approve(address spender, uint256 amount) returns (bool)",
  "function allowance(address owner, address spender) view returns (uint256)",
  "function decimals() view returns (uint8)",
  "function symbol() view returns (string)",
  "function name() view returns (string)",
  "function totalSupply() view returns (uint256)"
];
const REGISTRY_ABI = [
  "function confirmPayee(address payee, string name)",
  "function revokePayee(address payee)",
  "function isConfirmed(address payee) view returns (bool)",
  "function payeeInfo(address payee) view returns (string name, address registeredBy, uint256 registeredAt, bool confirmed)"
];
const STREAM_ABI = [
  "function createStream(address payee, uint256 ratePerSecond, uint256 durationSeconds) returns (uint256 streamId)",
  "function accruedTotal(uint256 streamId) view returns (uint256)",
  "function claimable(uint256 streamId) view returns (uint256)",
  "function claim(uint256 streamId) returns (uint256 amount)",
  "function topUp(uint256 streamId, uint256 amount)",
  "function cancel(uint256 streamId) returns (uint256 refunded)",
  "function getStream(uint256 streamId) view returns (address employer, address payee, uint256 ratePerSecond, uint256 startTime, uint256 deposit, uint256 claimed, bool cancelled, uint256 cancelTime)",
  "function nextStreamId() view returns (uint256)",
  "function streams(uint256) view returns (address employer, address payee, uint256 ratePerSecond, uint256 startTime, uint256 deposit, uint256 claimed, bool cancelled, uint256 cancelTime)",
  "function token() view returns (address)",
  "function registry() view returns (address)"
];
const VESTING_ABI = [
  "function createPlan(address beneficiary, address verifier) returns (uint256 planId)",
  "function addMilestone(uint256 planId, string description, uint256 amount, uint256 deadline) returns (uint256 milestoneId)",
  "function fund(uint256 planId)",
  "function completeMilestone(uint256 planId, uint256 milestoneId)",
  "function refundExpired(uint256 planId, uint256 milestoneId) returns (uint256 amount)",
  "function getMilestone(uint256 planId, uint256 milestoneId) view returns (string description, uint256 amount, uint256 deadline, bool completed, bool refunded, uint256 completedAt)",
  "function nextPlanId() view returns (uint256)",
  "function plans(uint256) view returns (address employer, address beneficiary, address verifier, uint256 totalAmount, uint256 funded, bool fundedFlag, uint256 milestoneCount)",
  "function milestones(uint256, uint256) view returns (string description, uint256 amount, uint256 deadline, bool completed, bool refunded, uint256 completedAt)",
  "function token() view returns (address)"
];

// --- providers / contracts -------------------------------------------------
const readProvider = new ethers.JsonRpcProvider(RPC_URL);
const tokenRead = new ethers.Contract(TUSD8, ERC20_ABI, readProvider);
const registryRead = new ethers.Contract(PAYEE_REGISTRY, REGISTRY_ABI, readProvider);
const streamRead = new ethers.Contract(STREAM_PAYROLL, STREAM_ABI, readProvider);
const vestingRead = new ethers.Contract(MILESTONE_VESTING, VESTING_ABI, readProvider);

let browserProvider = null; // ethers.BrowserProvider, set on connect
let signer = null;
let account = null;

function shortAddr(a) {
  return a ? a.slice(0, 6) + "..." + a.slice(-4) : "";
}
function txLink(hash) {
  return '<a href="' + EXPLORER + "/tx/" + hash + '" target="_blank" rel="noopener">' + hash + "</a>";
}
function fmt(amount) {
  return ethers.formatUnits(amount, DECIMALS);
}
function parseAmount(str) {
  // Human tUSD8 (decimal) -> base units (6 decimals).
  return ethers.parseUnits(String(str).trim(), DECIMALS);
}
function fmtTime(ts) {
  const n = Number(ts);
  if (!n) return "—";
  return new Date(n * 1000).toLocaleString();
}
function setStatus(el, msg, kind) {
  el.textContent = msg;
  el.className = "status" + (kind ? " " + kind : "");
}
function isUserRejection(err) {
  return err && (err.code === 4001 || err.code === "ACTION_REJECTED" ||
    (typeof err.message === "string" && err.message.toLowerCase().includes("user rejected")));
}
function txErrorMessage(err) {
  if (isUserRejection(err)) return "Transaction rejected in wallet.";
  if (err && err.reason) return err.reason;
  if (err && err.shortMessage) return err.shortMessage;
  return err && err.message ? err.message : String(err);
}
function requireWallet() {
  if (!signer || !account) throw new Error("Connect your wallet first.");
  return signer;
}
function needAddress(value, label) {
  if (!value || !ethers.isAddress(value.trim())) throw new Error(label + " is not a valid address.");
  return ethers.getAddress(value.trim());
}
function needUint(value, label) {
  const s = String(value).trim();
  if (!/^\d+$/.test(s)) throw new Error(label + " must be a whole number.");
  return BigInt(s);
}

// Runs a write: disables the button, sends the tx, waits for confirmation,
// shows the hash + explorer link, then runs onConfirmed (refresh).
async function runWrite(btn, statusEl, fn, onConfirmed) {
  const original = btn.textContent;
  btn.disabled = true;
  setStatus(statusEl, "Waiting for wallet confirmation…");
  try {
    const tx = await fn();
    setStatus(statusEl, "Transaction sent: " + tx.hash + " — waiting for confirmation…");
    const receipt = await tx.wait();
    if (receipt.status === 0) throw new Error("Transaction failed on-chain.");
    statusEl.innerHTML = "Confirmed. Tx: " + txLink(tx.hash);
    statusEl.className = "status ok";
    if (onConfirmed) await onConfirmed(receipt, tx);
  } catch (err) {
    setStatus(statusEl, txErrorMessage(err), "error");
  } finally {
    btn.disabled = false;
    btn.textContent = original;
  }
}

// Approve `amount` of tUSD8 for `spender` from the connected wallet, if the
// current allowance is not already enough. Returns the approve tx (or null).
async function ensureAllowance(spender, amount, statusEl) {
  const token = new ethers.Contract(TUSD8, ERC20_ABI, signer);
  const current = await token.allowance(account, spender);
  if (current >= amount) return null;
  setStatus(statusEl, "Approving " + fmt(amount) + " tUSD8…");
  const tx = await token.approve(spender, amount);
  await tx.wait();
  return tx;
}

// --- wallet ----------------------------------------------------------------
async function connectWallet() {
  const statusEl = document.getElementById("wallet-status");
  if (!window.ethereum) {
    setStatus(statusEl, "No wallet detected in this browser.", "error");
    return;
  }
  try {
    browserProvider = new ethers.BrowserProvider(window.ethereum);
    const accounts = await browserProvider.send("eth_requestAccounts", []);
    account = ethers.getAddress(accounts[0]);
    signer = await browserProvider.getSigner();
    await refreshWalletInfo();
  } catch (err) {
    setStatus(statusEl, txErrorMessage(err), "error");
  }
}

async function refreshWalletInfo() {
  const statusEl = document.getElementById("wallet-status");
  try {
    const tqday = await readProvider.getBalance(account);
    const tusd8 = await tokenRead.balanceOf(account);
    document.getElementById("wallet-address").textContent = account;
    document.getElementById("wallet-tqday").textContent =
      ethers.formatEther(tqday) + " tQDAY";
    document.getElementById("wallet-tusd8").textContent = fmt(tusd8) + " tUSD8";
    document.getElementById("wallet-info").style.display = "block";
    setStatus(statusEl, "Connected.", "ok");
  } catch (err) {
    setStatus(statusEl, "Connected, but balances could not be read: " + txErrorMessage(err), "error");
  }
}

async function addChain() {
  const statusEl = document.getElementById("wallet-status");
  if (!window.ethereum) {
    setStatus(statusEl, "No wallet detected in this browser.", "error");
    return;
  }
  try {
    await window.ethereum.request({
      method: "wallet_addEthereumChain",
      params: [{
        chainId: CHAIN_ID_HEX,
        chainName: "Aevum Testnet",
        rpcUrls: [RPC_URL],
        blockExplorerUrls: [EXPLORER],
        nativeCurrency: { name: "tQDAY", symbol: "tQDAY", decimals: 18 }
      }]
    });
    setStatus(statusEl, "Aevum testnet added to your wallet.", "ok");
  } catch (err) {
    setStatus(statusEl, txErrorMessage(err), "error");
  }
}

// --- payees ----------------------------------------------------------------
async function confirmPayee() {
  const statusEl = document.getElementById("payee-confirm-status");
  const btn = document.getElementById("btn-confirm-payee");
  let payee, name;
  try {
    payee = needAddress(document.getElementById("payee-address").value, "Payee address");
    name = document.getElementById("payee-name").value.trim();
    if (!name) throw new Error("Payee name must not be empty.");
    requireWallet();
  } catch (err) {
    setStatus(statusEl, err.message, "error");
    return;
  }
  const registry = new ethers.Contract(PAYEE_REGISTRY, REGISTRY_ABI, signer);
  await runWrite(btn, statusEl, () => registry.confirmPayee(payee, name), async () => {
    document.getElementById("payee-lookup-address").value = payee;
    await lookupPayee();
  });
}

async function lookupPayee() {
  const statusEl = document.getElementById("payee-lookup-status");
  const box = document.getElementById("payee-lookup-result");
  let payee;
  try {
    payee = needAddress(document.getElementById("payee-lookup-address").value, "Payee address");
  } catch (err) {
    setStatus(statusEl, err.message, "error");
    box.style.display = "none";
    return;
  }
  try {
    const info = await registryRead.payeeInfo(payee);
    const confirmed = await registryRead.isConfirmed(payee);
    box.innerHTML =
      "<p><strong>Name:</strong> " + escapeHtml(info.name || "(none)") + "</p>" +
      "<p><strong>Confirmed:</strong> " + (confirmed ? "yes" : "no") + "</p>" +
      "<p><strong>Registered by:</strong> <span class='mono'>" + info.registeredBy + "</span></p>" +
      "<p><strong>Registered at:</strong> " + fmtTime(info.registeredAt) + "</p>";
    box.style.display = "block";
    setStatus(statusEl, "", "");
  } catch (err) {
    box.style.display = "none";
    setStatus(statusEl, "Lookup failed: " + txErrorMessage(err), "error");
  }
}

async function revokePayee() {
  const statusEl = document.getElementById("payee-lookup-status");
  const btn = document.getElementById("btn-revoke-payee");
  let payee;
  try {
    payee = needAddress(document.getElementById("payee-lookup-address").value, "Payee address");
    requireWallet();
  } catch (err) {
    setStatus(statusEl, err.message, "error");
    return;
  }
  const registry = new ethers.Contract(PAYEE_REGISTRY, REGISTRY_ABI, signer);
  await runWrite(btn, statusEl, () => registry.revokePayee(payee), lookupPayee);
}

function escapeHtml(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({
    "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"
  }[c]));
}

// --- streams ---------------------------------------------------------------
let currentStreamId = null;
let streamRefreshTimer = null;

function updateDepositPreview() {
  const rateStr = document.getElementById("stream-rate").value.trim();
  const durStr = document.getElementById("stream-duration").value.trim();
  const preview = document.getElementById("stream-deposit-preview");
  try {
    if (!rateStr || !durStr) { preview.textContent = "—"; return; }
    const rate = parseAmount(rateStr);
    const duration = needUint(durStr, "Duration");
    if (rate <= 0n) throw new Error("rate must be > 0");
    preview.textContent = fmt(rate * duration);
  } catch (err) {
    preview.textContent = "—";
  }
}

async function createStream() {
  const statusEl = document.getElementById("stream-create-status");
  const btn = document.getElementById("btn-create-stream");
  let payee, rate, duration, deposit;
  try {
    payee = needAddress(document.getElementById("stream-payee").value, "Payee address");
    rate = parseAmount(document.getElementById("stream-rate").value);
    duration = needUint(document.getElementById("stream-duration").value, "Duration");
    if (rate <= 0n) throw new Error("Rate must be greater than 0.");
    if (duration === 0n) throw new Error("Duration must be greater than 0.");
    deposit = rate * duration;
    requireWallet();
  } catch (err) {
    setStatus(statusEl, err.message, "error");
    return;
  }
  // The payee must be confirmed on-chain or createStream reverts.
  try {
    const confirmed = await registryRead.isConfirmed(payee);
    if (!confirmed) {
      setStatus(statusEl, "This payee is not confirmed in PayeeRegistry yet. Confirm them above first.", "error");
      return;
    }
  } catch (err) {
    setStatus(statusEl, "Could not check payee confirmation: " + txErrorMessage(err), "error");
    return;
  }
  const stream = new ethers.Contract(STREAM_PAYROLL, STREAM_ABI, signer);
  let newStreamId = null;
  await runWrite(btn, statusEl, async () => {
    await ensureAllowance(STREAM_PAYROLL, deposit, statusEl);
    setStatus(statusEl, "Creating stream (deposit " + fmt(deposit) + " tUSD8)…");
    return stream.createStream(payee, rate, duration);
  }, async (receipt) => {
    // The StreamCreated event carries the new stream id.
    for (const log of receipt.logs) {
      try {
        const parsed = stream.interface.parseLog(log);
        if (parsed && parsed.name === "StreamCreated") {
          newStreamId = parsed.args.streamId;
          break;
        }
      } catch (err) { /* log is not from this contract */ }
    }
    if (newStreamId === null) {
      // Fallback: nextStreamId - 1 (this stream was just created).
      newStreamId = (await streamRead.nextStreamId()) - 1n;
    }
    statusEl.innerHTML = "Stream created — ID <strong>" + newStreamId.toString() + "</strong>. " +
      "Confirmed. Tx: " + txLink(receipt.hash);
    statusEl.className = "status ok";
    document.getElementById("stream-id").value = newStreamId.toString();
    await lookupStream();
    await refreshWalletInfo();
  });
}

async function lookupStream() {
  const statusEl = document.getElementById("stream-status");
  const box = document.getElementById("stream-result");
  const actions = document.getElementById("stream-actions");
  let id;
  try {
    id = needUint(document.getElementById("stream-id").value, "Stream ID");
  } catch (err) {
    setStatus(statusEl, err.message, "error");
    box.style.display = "none";
    actions.style.display = "none";
    stopStreamRefresh();
    return;
  }
  currentStreamId = id;
  await renderStream();
  startStreamRefresh();
}

async function renderStream() {
  const statusEl = document.getElementById("stream-status");
  const box = document.getElementById("stream-result");
  const actions = document.getElementById("stream-actions");
  const id = currentStreamId;
  if (id === null) return;
  try {
    const s = await streamRead.getStream(id);
    const claimable = await streamRead.claimable(id);
    const accrued = await streamRead.accruedTotal(id);
    const pct = s.deposit > 0n ? Number((accrued * 10000n) / s.deposit) / 100 : 0;
    const endTime = Number(s.startTime) + (s.ratePerSecond > 0n ? Number(s.deposit / s.ratePerSecond) : 0);
    box.innerHTML =
      "<p><strong>Stream " + id.toString() + "</strong>" + (s.cancelled ? " — cancelled" : "") + "</p>" +
      "<p>Employer: <span class='mono'>" + s.employer + "</span></p>" +
      "<p>Payee: <span class='mono'>" + s.payee + "</span></p>" +
      "<p>Rate: " + fmt(s.ratePerSecond) + " tUSD8 / second</p>" +
      "<p>Deposit: " + fmt(s.deposit) + " tUSD8 &middot; Claimed: " + fmt(s.claimed) + " tUSD8</p>" +
      "<p>Accrued total: " + fmt(accrued) + " tUSD8 &middot; Claimable now: <strong>" + fmt(claimable) + " tUSD8</strong></p>" +
      "<div class='progress'><div style='width:" + Math.min(100, pct) + "%'></div></div>" +
      "<p class='muted'>Accrued " + pct.toFixed(2) + "% of deposit. Started " + fmtTime(s.startTime) +
      " &middot; ends " + fmtTime(endTime) +
      (s.cancelled ? " &middot; cancelled " + fmtTime(s.cancelTime) : "") + "</p>";
    box.style.display = "block";
    actions.style.display = "block";
    setStatus(statusEl, "Live — refreshes every 5 seconds.", "");
  } catch (err) {
    box.style.display = "none";
    actions.style.display = "none";
    setStatus(statusEl, "Could not load stream: " + txErrorMessage(err), "error");
  }
}

function startStreamRefresh() {
  stopStreamRefresh();
  streamRefreshTimer = setInterval(() => { renderStream(); }, 5000);
}
function stopStreamRefresh() {
  if (streamRefreshTimer) { clearInterval(streamRefreshTimer); streamRefreshTimer = null; }
}

async function claimStream() {
  const statusEl = document.getElementById("stream-action-status");
  const btn = document.getElementById("btn-claim");
  if (currentStreamId === null) { setStatus(statusEl, "View a stream first.", "error"); return; }
  try { requireWallet(); } catch (err) { setStatus(statusEl, err.message, "error"); return; }
  const id = currentStreamId;
  const stream = new ethers.Contract(STREAM_PAYROLL, STREAM_ABI, signer);
  await runWrite(btn, statusEl, () => stream.claim(id), async () => {
    await renderStream();
    await refreshWalletInfo();
  });
}

async function topUpStream() {
  const statusEl = document.getElementById("stream-action-status");
  const btn = document.getElementById("btn-topup");
  let amount;
  try {
    if (currentStreamId === null) throw new Error("View a stream first.");
    amount = parseAmount(document.getElementById("topup-amount").value);
    if (amount <= 0n) throw new Error("Top-up amount must be greater than 0.");
    requireWallet();
    const s = await streamRead.getStream(currentStreamId);
    if (s.ratePerSecond === 0n) throw new Error("Stream has no rate.");
    if (amount % s.ratePerSecond !== 0n) {
      throw new Error("Amount must be a whole multiple of the stream rate (" +
        fmt(s.ratePerSecond) + " tUSD8/second).");
    }
  } catch (err) {
    setStatus(statusEl, err.message, "error");
    return;
  }
  const id = currentStreamId;
  const stream = new ethers.Contract(STREAM_PAYROLL, STREAM_ABI, signer);
  await runWrite(btn, statusEl, async () => {
    await ensureAllowance(STREAM_PAYROLL, amount, statusEl);
    setStatus(statusEl, "Topping up " + fmt(amount) + " tUSD8…");
    return stream.topUp(id, amount);
  }, async () => {
    await renderStream();
    await refreshWalletInfo();
  });
}

async function cancelStream() {
  const statusEl = document.getElementById("stream-action-status");
  const btn = document.getElementById("btn-cancel");
  if (currentStreamId === null) { setStatus(statusEl, "View a stream first.", "error"); return; }
  try { requireWallet(); } catch (err) { setStatus(statusEl, err.message, "error"); return; }
  const id = currentStreamId;
  const stream = new ethers.Contract(STREAM_PAYROLL, STREAM_ABI, signer);
  await runWrite(btn, statusEl, () => stream.cancel(id), async () => {
    await renderStream();
    await refreshWalletInfo();
  });
}

// --- vesting ---------------------------------------------------------------
let currentPlanId = null;
let currentMilestoneId = null;

async function createPlan() {
  const statusEl = document.getElementById("plan-create-status");
  const btn = document.getElementById("btn-create-plan");
  let beneficiary, verifier;
  try {
    beneficiary = needAddress(document.getElementById("plan-beneficiary").value, "Beneficiary address");
    verifier = needAddress(document.getElementById("plan-verifier").value, "Verifier address");
    requireWallet();
  } catch (err) {
    setStatus(statusEl, err.message, "error");
    return;
  }
  const vesting = new ethers.Contract(MILESTONE_VESTING, VESTING_ABI, signer);
  let newPlanId = null;
  await runWrite(btn, statusEl, () => vesting.createPlan(beneficiary, verifier), async (receipt) => {
    for (const log of receipt.logs) {
      try {
        const parsed = vesting.interface.parseLog(log);
        if (parsed && parsed.name === "PlanCreated") { newPlanId = parsed.args.planId; break; }
      } catch (err) { /* not from this contract */ }
    }
    if (newPlanId === null) newPlanId = (await vestingRead.nextPlanId()) - 1n;
    statusEl.innerHTML = "Plan created — ID <strong>" + newPlanId.toString() + "</strong>. " +
      "Confirmed. Tx: " + txLink(receipt.hash);
    statusEl.className = "status ok";
    document.getElementById("milestone-plan-id").value = newPlanId.toString();
    document.getElementById("fund-plan-id").value = newPlanId.toString();
    document.getElementById("lookup-plan-id").value = newPlanId.toString();
  });
}

async function addMilestone() {
  const statusEl = document.getElementById("milestone-add-status");
  const btn = document.getElementById("btn-add-milestone");
  let planId, desc, amount, deadline;
  try {
    planId = needUint(document.getElementById("milestone-plan-id").value, "Plan ID");
    desc = document.getElementById("milestone-desc").value.trim();
    if (!desc) throw new Error("Description must not be empty.");
    amount = parseAmount(document.getElementById("milestone-amount").value);
    if (amount <= 0n) throw new Error("Amount must be greater than 0.");
    const raw = document.getElementById("milestone-deadline").value;
    if (!raw) throw new Error("Pick a deadline.");
    deadline = BigInt(Math.floor(new Date(raw).getTime() / 1000));
    if (deadline <= BigInt(Math.floor(Date.now() / 1000))) {
      throw new Error("Deadline must be in the future.");
    }
    requireWallet();
  } catch (err) {
    setStatus(statusEl, err.message, "error");
    return;
  }
  const vesting = new ethers.Contract(MILESTONE_VESTING, VESTING_ABI, signer);
  let newMilestoneId = null;
  await runWrite(btn, statusEl, () => vesting.addMilestone(planId, desc, amount, deadline), async (receipt) => {
    for (const log of receipt.logs) {
      try {
        const parsed = vesting.interface.parseLog(log);
        if (parsed && parsed.name === "MilestoneAdded") { newMilestoneId = parsed.args.milestoneId; break; }
      } catch (err) { /* not from this contract */ }
    }
    const suffix = newMilestoneId === null ? "" : " Milestone ID <strong>" + newMilestoneId.toString() + "</strong>.";
    statusEl.innerHTML = "Milestone added." + suffix + " Confirmed. Tx: " + txLink(receipt.hash);
    statusEl.className = "status ok";
    if (newMilestoneId !== null) document.getElementById("lookup-milestone-id").value = newMilestoneId.toString();
  });
}

async function fundPlan() {
  const statusEl = document.getElementById("fund-status");
  const btn = document.getElementById("btn-fund-plan");
  let planId;
  try {
    planId = needUint(document.getElementById("fund-plan-id").value, "Plan ID");
    requireWallet();
  } catch (err) {
    setStatus(statusEl, err.message, "error");
    return;
  }
  // Fund transfers the plan's exact totalAmount.
  let total;
  try {
    const plan = await vestingRead.plans(planId);
    total = plan.totalAmount;
    if (total === 0n) throw new Error("This plan has no milestones yet (total amount is 0).");
    if (plan.fundedFlag) throw new Error("This plan is already funded.");
  } catch (err) {
    setStatus(statusEl, err.message, "error");
    return;
  }
  const vesting = new ethers.Contract(MILESTONE_VESTING, VESTING_ABI, signer);
  await runWrite(btn, statusEl, async () => {
    await ensureAllowance(MILESTONE_VESTING, total, statusEl);
    setStatus(statusEl, "Funding plan with " + fmt(total) + " tUSD8…");
    return vesting.fund(planId);
  }, refreshWalletInfo);
}

async function lookupMilestone() {
  const statusEl = document.getElementById("milestone-status");
  const box = document.getElementById("milestone-result");
  const actions = document.getElementById("milestone-actions");
  let planId, milestoneId;
  try {
    planId = needUint(document.getElementById("lookup-plan-id").value, "Plan ID");
    milestoneId = needUint(document.getElementById("lookup-milestone-id").value, "Milestone ID");
  } catch (err) {
    setStatus(statusEl, err.message, "error");
    box.style.display = "none";
    actions.style.display = "none";
    return;
  }
  currentPlanId = planId;
  currentMilestoneId = milestoneId;
  try {
    const plan = await vestingRead.plans(planId);
    const m = await vestingRead.getMilestone(planId, milestoneId);
    const state = m.completed ? "completed" : (m.refunded ? "refunded" : "pending");
    box.innerHTML =
      "<p><strong>Plan " + planId.toString() + " — Milestone " + milestoneId.toString() + "</strong> (" + state + ")</p>" +
      "<p>Description: " + escapeHtml(m.description || "(none)") + "</p>" +
      "<p>Amount: " + fmt(m.amount) + " tUSD8 &middot; Deadline: " + fmtTime(m.deadline) +
      (m.completed ? " &middot; Completed: " + fmtTime(m.completedAt) : "") + "</p>" +
      "<p class='muted'>Employer: <span class='mono'>" + plan.employer + "</span><br>" +
      "Beneficiary: <span class='mono'>" + plan.beneficiary + "</span><br>" +
      "Verifier: <span class='mono'>" + plan.verifier + "</span><br>" +
      "Plan total: " + fmt(plan.totalAmount) + " tUSD8 &middot; Funded: " + (plan.fundedFlag ? "yes" : "no") +
      " &middot; Milestones: " + plan.milestoneCount.toString() + "</p>";
    box.style.display = "block";
    actions.style.display = "block";
    setStatus(statusEl, "", "");
  } catch (err) {
    box.style.display = "none";
    actions.style.display = "none";
    setStatus(statusEl, "Could not load milestone: " + txErrorMessage(err), "error");
  }
}

async function completeMilestone() {
  const statusEl = document.getElementById("milestone-action-status");
  const btn = document.getElementById("btn-complete-milestone");
  if (currentPlanId === null || currentMilestoneId === null) {
    setStatus(statusEl, "View a milestone first.", "error");
    return;
  }
  try { requireWallet(); } catch (err) { setStatus(statusEl, err.message, "error"); return; }
  const vesting = new ethers.Contract(MILESTONE_VESTING, VESTING_ABI, signer);
  await runWrite(btn, statusEl,
    () => vesting.completeMilestone(currentPlanId, currentMilestoneId),
    async () => { await lookupMilestone(); await refreshWalletInfo(); });
}

async function refundMilestone() {
  const statusEl = document.getElementById("milestone-action-status");
  const btn = document.getElementById("btn-refund-milestone");
  if (currentPlanId === null || currentMilestoneId === null) {
    setStatus(statusEl, "View a milestone first.", "error");
    return;
  }
  try { requireWallet(); } catch (err) { setStatus(statusEl, err.message, "error"); return; }
  const vesting = new ethers.Contract(MILESTONE_VESTING, VESTING_ABI, signer);
  await runWrite(btn, statusEl,
    () => vesting.refundExpired(currentPlanId, currentMilestoneId),
    async () => { await lookupMilestone(); await refreshWalletInfo(); });
}

// --- wiring ----------------------------------------------------------------
document.getElementById("btn-connect").addEventListener("click", connectWallet);
document.getElementById("btn-add-chain").addEventListener("click", addChain);
document.getElementById("btn-confirm-payee").addEventListener("click", confirmPayee);
document.getElementById("btn-lookup-payee").addEventListener("click", lookupPayee);
document.getElementById("btn-revoke-payee").addEventListener("click", revokePayee);
document.getElementById("btn-create-stream").addEventListener("click", createStream);
document.getElementById("btn-lookup-stream").addEventListener("click", lookupStream);
document.getElementById("btn-claim").addEventListener("click", claimStream);
document.getElementById("btn-topup").addEventListener("click", topUpStream);
document.getElementById("btn-cancel").addEventListener("click", cancelStream);
document.getElementById("btn-create-plan").addEventListener("click", createPlan);
document.getElementById("btn-add-milestone").addEventListener("click", addMilestone);
document.getElementById("btn-fund-plan").addEventListener("click", fundPlan);
document.getElementById("btn-lookup-milestone").addEventListener("click", lookupMilestone);
document.getElementById("btn-complete-milestone").addEventListener("click", completeMilestone);
document.getElementById("btn-refund-milestone").addEventListener("click", refundMilestone);
document.getElementById("stream-rate").addEventListener("input", updateDepositPreview);
document.getElementById("stream-duration").addEventListener("input", updateDepositPreview);

if (!window.ethereum) {
  document.getElementById("no-wallet").style.display = "block";
  document.getElementById("wallet-controls").style.display = "none";
} else {
  // Reconnect silently if the wallet is already authorized.
  window.ethereum.request({ method: "eth_accounts" }).then((accounts) => {
    if (accounts && accounts.length > 0) connectWallet();
  }).catch(() => { /* stay in read-only mode */ });
  window.ethereum.on("accountsChanged", (accounts) => {
    if (!accounts || accounts.length === 0) {
      account = null; signer = null;
      document.getElementById("wallet-info").style.display = "none";
      setStatus(document.getElementById("wallet-status"), "Wallet disconnected.", "");
    } else {
      connectWallet();
    }
  });
  window.ethereum.on("chainChanged", () => { window.location.reload(); });
}
