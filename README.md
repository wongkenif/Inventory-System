# Inventory Loan Tracker

A small browser-based inventory system for tracking hardware loans, due dates, returns, and overdue items. It uses a dependency-free PowerShell backend and stores records in `data/inventory.json`.

## Run

```powershell
.\server.ps1
```

Then open:

```text
http://localhost:8080
```

Use a different port if needed:

```powershell
.\server.ps1 -Port 8090
```

## What it does

- Add hardware such as microphones, cameras, laptops, adapters, or other loanable items.
- Loan an item to a borrower with a loan date and due date.
- Mark loaned items as returned.
- See total, available, loaned, and overdue counts.
- Search by item, borrower, department, serial number, location, or notes.
- Filter by all, available, loaned, or overdue items.

The data file is plain JSON, so it can be backed up or inspected easily.
