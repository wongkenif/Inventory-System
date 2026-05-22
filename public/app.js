const state = {
    items: [],
    query: "",
    status: "all"
};

const itemList = document.querySelector("#itemList");
const itemTemplate = document.querySelector("#itemTemplate");
const loanDialog = document.querySelector("#loanDialog");
const loanForm = document.querySelector("#loanForm");

const todayDate = () => new Date().toISOString().slice(0, 10);

function isOverdue(item) {
    return item.loan && item.loan.dueAt < todayDate();
}

function itemStatus(item) {
    if (isOverdue(item)) return "overdue";
    if (item.loan) return "loaned";
    return "available";
}

function statusLabel(status) {
    return {
        available: "Available",
        loaned: "Loaned out",
        overdue: "Overdue"
    }[status];
}

function formatDate(value) {
    if (!value) return "";
    return new Date(`${value}T00:00:00`).toLocaleDateString(undefined, {
        year: "numeric",
        month: "short",
        day: "numeric"
    });
}

function searchableText(item) {
    return [
        item.name,
        item.category,
        item.serialNumber,
        item.location,
        item.notes,
        item.loan?.borrower,
        item.loan?.department,
        item.loan?.purpose
    ].filter(Boolean).join(" ").toLowerCase();
}

async function api(path, options = {}) {
    const response = await fetch(path, {
        headers: { "Content-Type": "application/json" },
        ...options
    });

    if (!response.ok) {
        const message = await response.text();
        throw new Error(message || "Request failed");
    }

    return response.json();
}

async function loadItems() {
    const data = await api("/api/items");
    state.items = data.items || [];
    render();
}

function renderStats(items) {
    const overdue = items.filter(isOverdue).length;
    const loaned = items.filter((item) => item.loan).length;

    document.querySelector("#totalCount").textContent = items.length;
    document.querySelector("#availableCount").textContent = items.length - loaned;
    document.querySelector("#loanedCount").textContent = loaned;
    document.querySelector("#overdueCount").textContent = overdue;
}

function filteredItems() {
    const query = state.query.trim().toLowerCase();

    return state.items.filter((item) => {
        const status = itemStatus(item);
        const statusMatches = state.status === "all" || status === state.status;
        const queryMatches = !query || searchableText(item).includes(query);
        return statusMatches && queryMatches;
    });
}

function render() {
    renderStats(state.items);
    const items = filteredItems();
    itemList.innerHTML = "";

    if (!items.length) {
        const empty = document.createElement("div");
        empty.className = "empty";
        empty.textContent = "No hardware matches this view.";
        itemList.append(empty);
        return;
    }

    items.forEach((item) => {
        const status = itemStatus(item);
        const node = itemTemplate.content.firstElementChild.cloneNode(true);

        node.querySelector("h3").textContent = item.name || "Unnamed hardware";
        const pill = node.querySelector(".status-pill");
        pill.textContent = statusLabel(status);
        pill.classList.add(`status-${status}`);

        const metaParts = [
            item.category,
            item.serialNumber ? `Asset: ${item.serialNumber}` : "",
            item.location ? `Location: ${item.location}` : ""
        ].filter(Boolean);

        node.querySelector(".meta").textContent = metaParts.join(" · ");

        const actions = node.querySelector(".actions");
        if (item.loan) {
            const returnButton = document.createElement("button");
            returnButton.className = "danger";
            returnButton.type = "button";
            returnButton.textContent = "Mark returned";
            returnButton.addEventListener("click", () => returnItem(item.id));
            actions.append(returnButton);
        } else {
            const loanButton = document.createElement("button");
            loanButton.className = "secondary";
            loanButton.type = "button";
            loanButton.textContent = "Loan out";
            loanButton.addEventListener("click", () => openLoanDialog(item));
            actions.append(loanButton);
        }

        const details = node.querySelector(".loan-details");
        if (item.loan) {
            details.innerHTML = `
                <div><strong>Borrower:</strong> ${escapeHtml(item.loan.borrower || "Not recorded")}</div>
                <div><strong>Department:</strong> ${escapeHtml(item.loan.department || "Not recorded")}</div>
                <div><strong>Loan period:</strong> ${formatDate(item.loan.loanedAt)} to ${formatDate(item.loan.dueAt)}</div>
                <div><strong>Purpose:</strong> ${escapeHtml(item.loan.purpose || "Not recorded")}</div>
            `;
        } else {
            details.textContent = item.notes || "Ready to loan out.";
        }

        itemList.append(node);
    });
}

function escapeHtml(value) {
    return String(value)
        .replaceAll("&", "&amp;")
        .replaceAll("<", "&lt;")
        .replaceAll(">", "&gt;")
        .replaceAll('"', "&quot;")
        .replaceAll("'", "&#039;");
}

function openLoanDialog(item) {
    loanForm.reset();
    loanForm.itemId.value = item.id;
    loanForm.loanedAt.value = todayDate();
    loanForm.dueAt.value = todayDate();
    document.querySelector("#loanTitle").textContent = item.name;
    loanDialog.showModal();
}

async function returnItem(id) {
    await api(`/api/items/${encodeURIComponent(id)}/return`, { method: "POST" });
    await loadItems();
}

document.querySelector("#itemForm").addEventListener("submit", async (event) => {
    event.preventDefault();
    const form = event.currentTarget;
    const body = Object.fromEntries(new FormData(form).entries());
    await api("/api/items", { method: "POST", body: JSON.stringify(body) });
    form.reset();
    await loadItems();
});

loanForm.addEventListener("submit", async (event) => {
    event.preventDefault();
    const body = Object.fromEntries(new FormData(loanForm).entries());
    const id = body.itemId;
    delete body.itemId;
    await api(`/api/items/${encodeURIComponent(id)}/loan`, {
        method: "POST",
        body: JSON.stringify(body)
    });
    loanDialog.close();
    await loadItems();
});

document.querySelector("#closeDialog").addEventListener("click", () => loanDialog.close());
document.querySelector("#refreshBtn").addEventListener("click", loadItems);
document.querySelector("#searchInput").addEventListener("input", (event) => {
    state.query = event.target.value;
    render();
});
document.querySelector("#statusFilter").addEventListener("change", (event) => {
    state.status = event.target.value;
    render();
});

loadItems().catch((error) => {
    itemList.innerHTML = `<div class="empty">Could not load inventory: ${escapeHtml(error.message)}</div>`;
});
