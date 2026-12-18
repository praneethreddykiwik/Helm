---
id: import-excel
nav: Import from Excel
group: settings
order: 25
areas: controls, staff, inventory, vendors
---
# Import from Excel or CSV

Bring in your staff, stock, vendors or dishes from a sheet you already have. Press **Import from Excel / CSV** on the Staff or Inventory page, or open **Settings → Import & custom fields** and pick the list (**Import staff**, **Import dishes** and so on). (Not in the free trial.)

1. Choose the file: **.xlsx** or **.csv**, up to 10 MB and 5,000 rows. An old .xls file must be saved as .xlsx first.
2. Check which column goes where. Extra columns can be kept as your own fields or ignored.
3. Press **Next: check rows**. Rows with a problem are marked. Rows already in Helm are **skipped** unless you choose **Update them with this sheet**.
4. Press **Import**. Nothing is written before this.
5. Read the result. **Download rows to fix** gives you the rows that did not go in. (In the first studio setup there is also **Undo this import**, which takes back the rows it added.)

@shot m-import | Check rows: one phone number was damaged by Excel, one person is already in Helm.

## What Helm stops for you
- **Damaged phone numbers** - Excel sometimes turns a number into 9.19848E+11. Helm refuses it: format the column as **Text**, type the numbers again and save.
- **Quantities with a unit** - "50 m" or "10 l" is refused instead of becoming a huge number. Write 50 and put the unit in its own column. Short forms such as "2 lakh" work only for money.
- **Veg and non-veg** - a sheet with only prices never changes a dish's veg / non-veg mark. New dishes without that column get a guess, marked **our guess**: check them.
- **Too many rows** - Helm tells you when the sheet has more than 5,000 rows. Split it.
- **No connection** - if Helm can't read what you already have, it imports nothing, so nobody is added twice.

**Who can do what:** people who can edit that list.
