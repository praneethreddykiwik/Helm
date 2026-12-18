// due-plan.mjs - R296 (0473): which queues does this run open?
// comms-dispatch runs every minute. Before R296 every run asked every queue "anything to send?" (about 20 database calls),
// almost always for nothing. Now ONE call (comms_dispatch_due) names the queues that have a message waiting and the run
// opens only those. Every COMMS_FULL_SWEEP_MIN minutes (10 by default) the database answers "sweep" and the run opens every
// queue as before - the safety net: even a wrong list delays a message by one sweep at most.
// Fail open, always: no answer, an error, an older database, an answer this code does not fully understand -> open EVERY
// queue (exactly the behaviour before R296). COMMS_FULL_SWEEP_MIN=1 -> every run is a full run and the call is not made.
// Pure functions + one RPC helper; no secrets, nothing logged.

// the lane names this sender understands (0473 answers with these)
export const LANES = Object.freeze(["comms", "trial_reminder", "trial_retention", "assign_notify", "task_wa", "delivery_reminder",
  "vendor_request", "vendor_bill", "runsheet", "staff_email", "staff_update", "eve_email", "eve_whatsapp", "cantwork",
  "enquiry_reply", "helm_notice", "welcome"]);
const KNOWN = new Set(LANES);
export const DUE_MARKER = "r296-0473";

const FULL = (why) => ({ full: true, lanes: new Set(), why });

// minutes between two full sweeps: a whole number 1..60, anything else -> 10
export function sweepMinutes(v) {
  const s = String(v ?? "").trim();
  if (!/^[0-9]{1,2}$/.test(s)) return 10;
  const n = Number(s);
  return n >= 1 && n <= 60 ? n : 10;
}

// the plan for this run from the database answer; only a complete, understood "not a sweep" answer narrows the run
export function planFrom(data) {
  if (!data || typeof data !== "object" || Array.isArray(data)) return FULL("no_answer");
  if (data.marker !== DUE_MARKER || !Array.isArray(data.lanes)) return FULL("no_answer");
  if (data.sweep !== false) return FULL("sweep");
  const lanes = new Set();
  for (const x of data.lanes) {
    if (typeof x !== "string" || !KNOWN.has(x)) return FULL("unknown_lane");   // a newer database than this sender
    lanes.add(x);
  }
  return { full: false, lanes, why: "due" };
}

// ask the database (service role). minutes <= 1 -> a full run without the call (the switch back to the old behaviour)
export async function duePlan(admin, minutes) {
  if (!(minutes > 1)) return FULL("every_run");
  try {
    const { data, error } = await admin.rpc("comms_dispatch_due", { p_sweep_minutes: minutes });
    if (error) return FULL("error");
    return planFrom(data);
  } catch (_) { return FULL("error"); }
}

// does this run open the lane?
export function laneOn(plan, lane) {
  return !plan || plan.full !== false || plan.lanes.has(lane);
}
// is there anything at all to open in this run?
export function anyLane(plan) {
  return !plan || plan.full !== false || plan.lanes.size > 0;
}
