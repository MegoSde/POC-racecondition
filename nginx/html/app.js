function $(id) { return document.getElementById(id); }

const ARCHS = [
    {
        id: "naive",
        name: "Naive (DB BLL, no constraints)",
        freeSeatsUrl: "/api/naive/free-seats",  // GET ?date=YYYY-MM-DD
        reserveUrl: "/api/naive/reserve"        // POST JSON
    },
    {
        id: "strict",
        name: "Strict (DB BLL, constraint + transaction)",
        freeSeatsUrl: "/api/strict/free-seats",  // GET ?date=YYYY-MM-DD
        reserveUrl: "/api/strict/reserve"        // POST JSON
    },
    {
        id: "apibll-notx",
        name: "API BLL (no tx) + strict constraints, no transaction",
        freeSeatsUrl: "/api/strict/free-seats",     // genbrug strict free-seats
        reserveUrl: "/api/apibll-notx/reserve"
    },
    {
        id: "singleton",
        name: "API Singleton (mutex) – single instance safe",
        freeSeatsUrl: "/api/singleton/free-seats",   // genbrug strict free seats
        reserveUrl: "/api/singleton/reserve"
    },
    {
        id: "load",
        name: "API Loadbalance (multi instance of API Singleton)",
        freeSeatsUrl: "/api/load/free-seats",
        reserveUrl: "/api/load/reserve"
    }
];

function getSelectedArch() {
    const id = $("arch").value;
    return ARCHS.find(a => a.id === id) ?? ARCHS[0];
}


let lastSlots = [];
let selectedStart = null; // Date object for selected slot start (local)
let selectedIso = null;   // exact string from API for matching/highlighting

function setStatus(msg, kind = "info") {
    const el = $("status");
    el.textContent = msg || "";
    el.className = `status ${kind}`;
}
function setBookingSummary(text) {
    $("bookingSummary").textContent = text;
}

function updateBookButtonState() {
    const nameOk = $("name").value.trim().length > 0;
    const slotOk = !!selectedStart;
    $("btnReserve").disabled = !(nameOk && slotOk);
}

function pad2(n) { return String(n).padStart(2, "0"); }
function toHHMM(dt) { return `${pad2(dt.getHours())}:${pad2(dt.getMinutes())}`; }

function groupByHour(slots) {
    const map = new Map();
    for (const s of slots) {
        const dt = new Date(s.slotStart);
        const hourKey = `${pad2(dt.getHours())}:00`;
        if (!map.has(hourKey)) map.set(hourKey, []);
        map.get(hourKey).push(s);
    }
    for (const arr of map.values()) {
        arr.sort((a, b) => new Date(a.slotStart) - new Date(b.slotStart));
    }
    return new Map([...map.entries()].sort((a, b) => a[0].localeCompare(b[0])));
}

function readPartySize() {
    const n = parseInt($("size").value, 10);
    return Number.isFinite(n) && n > 0 ? n : 1;
}

function setReservationTime(dt) {
    $("time").value = toHHMM(dt); // hidden input used for booking
}

function computeAffectedIsoSet(startDt, slotList) {
    // highlight slots in [start, start+2h) i 15-min step
    const set = new Set();
    const end = new Date(startDt.getTime() + 2 * 60 * 60 * 1000);

    // We rely on slotList (including dummy) having .slotStart ISO strings.
    for (const s of slotList) {
        const d = new Date(s.slotStart);
        if (d >= startDt && d < end) set.add(s.slotStart);
    }
    return set;
}

function makeDummyTailSlots(slots) {
    if (!Array.isArray(slots) || slots.length === 0) return slots;

    const sorted = [...slots].sort((a, b) => new Date(a.slotStart) - new Date(b.slotStart));
    const lastReal = new Date(sorted[sorted.length - 1].slotStart);
    
    const endVisual = new Date(lastReal);
    endVisual.setMinutes(59, 59, 999);
    endVisual.setHours(endVisual.getHours() + 1);

    const totalSeats = sorted[0].totalSeats ?? 0;
    const tail = [];

    for (let i = 1; i <= 8; i++) {
        const dt = new Date(lastReal.getTime() + i * 15 * 60 * 1000);

        if (dt > endVisual) break;

        tail.push({
            slotStart: dt.toISOString(),
            slotEnd: new Date(dt.getTime() + 2 * 60 * 60 * 1000).toISOString(),
            totalSeats,
            bookedSeats: null,
            freeSeats: null,
            __dummy: true
        });
    }

    return sorted.concat(tail);
}


function setSelectionFromSlot(s, allSlots) {
    const dt = new Date(s.slotStart);
    selectedStart = dt;
    selectedIso = s.slotStart;

    setReservationTime(dt);
    const end = new Date(dt.getTime() + 2 * 60 * 60 * 1000);
    setBookingSummary(`${toHHMM(dt)}–${toHHMM(end)} · ${readPartySize()} pladser`);
    updateBookButtonState();

    // re-render with highlight
    renderGrid(allSlots);
}

function renderGrid(slotsRaw) {
    const grid = $("grid");
    grid.innerHTML = "";

    const partySize = readPartySize();
    const slots = makeDummyTailSlots(slotsRaw);

    if (!Array.isArray(slots) || slots.length === 0) {
        grid.textContent = "Ingen tider (lukket?)";
        return;
    }

    const affected = selectedStart ? computeAffectedIsoSet(selectedStart, slots) : new Set();
    const byHour = groupByHour(slots);

    for (const [hour, hourSlots] of byHour.entries()) {
        const row = document.createElement("div");
        row.className = "hour-row";

        const label = document.createElement("div");
        label.className = "hour-label";
        label.textContent = hour;
        row.appendChild(label);

        // ensure fixed 4 cells: 00,15,30,45
        const cells = new Map([[0, null], [15, null], [30, null], [45, null]]);
        for (const s of hourSlots) {
            const m = new Date(s.slotStart).getMinutes();
            if (cells.has(m)) cells.set(m, s);
        }

        for (const m of [0, 15, 30, 45]) {
            const s = cells.get(m);

            const slot = document.createElement("div");
            slot.className = "slot";

            // If missing cell (should be rare), show placeholder dummy
            if (!s) {
                slot.classList.add("dummy");
                slot.innerHTML = `
          <div class="slot-line">
            <span class="slot-time">${hour.slice(0,2)}:${pad2(m)}</span>
            <span class="slot-seats">—</span>
            <span class="slot-booked">(—)</span>
          </div>
        `;
                row.appendChild(slot);
                continue;
            }

            const dt = new Date(s.slotStart);
            const hhmm = toHHMM(dt);

            const isDummy = !!s.__dummy;
            const free = s.freeSeats;
            const booked = s.bookedSeats;

            const notEnough = !isDummy && (typeof free === "number") && free < partySize;

            if (isDummy) {
                slot.classList.add("dummy");
                slot.setAttribute("aria-hidden", "true");
                slot.setAttribute("role", "presentation");
                slot.tabIndex = -1;
            }
            
            if (notEnough) {
                slot.classList.add("disabled");
                slot.setAttribute("aria-disabled", "true");
            }


            if (!isDummy && !notEnough) slot.classList.add("clickable");

            if (selectedIso && s.slotStart === selectedIso) slot.classList.add("selected");
            else if (affected.has(s.slotStart)) slot.classList.add("affected");

            // Content: time big and compact on one line
            const freeText = isDummy ? "—" : String(free);
            const bookedText = isDummy ? "—" : String(booked);

            slot.innerHTML = `
        <div class="slot-line">
          <span class="slot-time">${hhmm}</span>
          <span class="slot-seats">${freeText}</span>
          <span class="slot-booked">(${bookedText})</span>
        </div>
      `;

            if (!isDummy && !notEnough) {
                slot.addEventListener("click", () => setSelectionFromSlot(s, slotsRaw));
            }

            row.appendChild(slot);
        }

        grid.appendChild(row);
    }
}

async function loadSlots(silent = false) {
    const d = $("date").value;
    if (!d) {
        setStatus("Vælg en dato først.", "warn");
        return;
    }

    try {
        if(!silent) setStatus("Henter ledige tider...", "info");
        const arch = getSelectedArch();
        const res = await fetch(`${arch.freeSeatsUrl}?date=${encodeURIComponent(d)}`);
        if (!res.ok) throw new Error(await res.text());

        lastSlots = await res.json();

        // reset selection on date change/load (but keep time if possible)
        selectedStart = null;
        selectedIso = null;

        renderGrid(lastSlots);
        if(!silent) setStatus("", "info");
        setBookingSummary("Vælg et tidspunkt");
        updateBookButtonState();
    } catch (e) {
        lastSlots = [];
        renderGrid([]);
        setStatus(`Kunne ikke hente tider: ${e?.message ?? e}`, "error");
    }
}

async function reserve() {
    const d = $("date").value;
    const name = $("name").value.trim();
    const size = readPartySize();
    const t = $("time").value; // hidden

    if (!d || !name) {
        setStatus("Udfyld dato og navn.", "warn");
        return;
    }

    // kræv at bruger har valgt et slot (ellers booker den bare hidden default time)
    if (!selectedStart) {
        setStatus("Vælg et tidspunkt i grid'et først.", "warn");
        return;
    }

    const start = `${d}T${t}:00`;

    try {
        setStatus("Booker...", "info");
        const arch = getSelectedArch();
        const res = await fetch(arch.reserveUrl, {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({
                startTime: start,
                customerName: name,
                partySize: size
            })
        });

        if (!res.ok) {
            const err = await res.text();
            setStatus(`Booking fejlet: ${err || res.status}`, "error");
            return;
        }

        setStatus("Booking fuldført", "ok");
        $("status").scrollIntoView({ block: "nearest", behavior: "smooth" });


        // after booking, reload and clear selection (or keep selection if you prefer)
        await loadSlots(true);

        setTimeout(() => {
            // kun ryd hvis der ikke er kommet en ny fejl/nyt info siden
            const el = $("status");
            if (el.className.includes("ok")) setStatus("", "info");
        }, 2400);
    } catch (e) {
        setStatus(`Booking fejlet: ${e?.message ?? e}`, "error");
    }
}

document.addEventListener("DOMContentLoaded", () => {
    // Populate architecture dropdown
    const sel = $("arch");
    sel.innerHTML = "";
    for (const a of ARCHS) {
        const opt = document.createElement("option");
        opt.value = a.id;
        opt.textContent = a.name;
        sel.appendChild(opt);
    }
    sel.value = ARCHS[0].id;

// When changing architecture, clear selection and reload slots
    sel.addEventListener("change", () => {
        selectedStart = null;
        selectedIso = null;
        setStatus("", "info");
        loadSlots();
    });

    const today = new Date();
    $("date").value = `${today.getFullYear()}-${pad2(today.getMonth() + 1)}-${pad2(today.getDate())}`;

    $("btnLoad").addEventListener("click", loadSlots);
    $("btnReserve").addEventListener("click", reserve);

    $("date").addEventListener("change", loadSlots);

    // re-render when party size changes (disable/enable slots dynamically)
    $("size").addEventListener("input", () => {
        renderGrid(lastSlots);
        if (selectedStart) {
            const end = new Date(selectedStart.getTime() + 2 * 60 * 60 * 1000);
            setBookingSummary(`${toHHMM(selectedStart)}–${toHHMM(end)} · ${readPartySize()} pladser`);
        }
        updateBookButtonState();
    });
    
    $("name").addEventListener("input", updateBookButtonState);


    if ("requestIdleCallback" in window) requestIdleCallback(loadSlots);
    else setTimeout(loadSlots, 0);

});
