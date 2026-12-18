---
id: stock
nav: Stock: Reserved → Given out → Back
group: planning
order: 20
areas: inventory, command
---
# Stock for an event: Reserved → Given out → Back

Every item you use for an event goes through the same steps, and Inventory, Teardown & returns, the event-day pages and Closure all use the same words.

| Word | What it means |
|---|---|
| **Reserved** | Held for this event. Nobody has taken it yet. |
| **Given out** | With a person. Helm notes who has it and when it went out. |
| **Back** | It came back fine. The button is **Back OK**. |
| **Missing** | It did not come back. It comes off what you own. |
| **Damaged** | It came back broken. It comes off what you own. |

If you reserved something and nobody ever took it out, there is nothing to return. Teardown shows it as **"Reserved — never taken out, nothing to return"**, and Helm releases it for you after the last day of the event (or the last stock date you set). On the event day nothing is freed by itself: Teardown has a button **Release what was never taken out**, which lists the items and asks first.

## Before the event: reserve
1. Open the event and go to **Inventory**.
2. Under **Stock for this event**, pick the item and how many, then press **Reserve**.
3. If you don't need it any more, press **Release**. Part given out and part still held? You can release the part that is still held. The stock is free again. Nothing gets deleted.

## When stock leaves the store: give it out
- **In Inventory:** in the event's row press **Give out**, choose who it goes to (**Given to**) and press **Give out**. You can also use the **Given out & back** tab.
- **On the event day (Event-day command → Live stock requests):**
  1. Type in the search box to find the item. The list scrolls and works on a phone. If you don't keep it in stock, pick **Use "…" — not from stock**.
  2. Enter how many and press **＋ Ask**.
  3. Press **Give out** on the request, choose the person and press **Give out**. This takes the stock out of Inventory, so the numbers match everywhere. If there isn't enough free, Helm says how many are free and offers to give out just those.
  4. **Not needed** closes the request. **Sourced** is for shortages you are renting or buying.

## When it comes back: mark it back
1. Go to **Teardown & returns** (or Wrap-up on the event day), the event's Inventory page, or the **Given out & back** tab. Everything fine? Press **Back OK**. Something broken, missing or still out? Press **Problem**.
2. Enter how many came back OK, how many are damaged and how many are missing - or **Some are still out** (the rest stays Out). For consumable items Helm asks how many are left over; the rest counts as used, not lost. Damaged or missing lines ask for a photo (a stock setting, on by default).
3. Confirm. Missing and damaged items come off your stock, once only, and appear under **Missing & damaged** on Inventory for follow-up.
4. **More than one trip?** Enter what came back now. The rest stays **Given out**, and you finish it later. On the crew link, crew type the **total back so far** (first 12, then 20 of 20). Found a missing piece later? Mark it found, and it counts as yours again.
5. When everything given out for that item is back, the reservation ends after the event.

## History of an item
In **Inventory → Stock items**, press **History** on any item. You'll see every time it went out: which event, who it was given to, when it went out and when it came back. If it's still out, it shows **Not back yet**.

## Closing the event
In the **Closure** checklist, **All stock back** only stops you closing when something went **Out** and hasn't come **Back**. Stock that was reserved but never taken out doesn't stop you. Missing or damaged stock shows as a warning.

## Who can do what
- **Give out / Mark back on the event-day pages:** anyone whose role can edit **Event-day command**, for example a supervisor.
- **Reserve, Release, Give out and Mark back in Inventory:** anyone who can edit **Inventory**. Event-day editors can also mark back stock that was given out for an event.
- **See History:** anyone who can view Inventory.
- Each studio sees only its own stock.
