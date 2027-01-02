# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Fixed

- On a wallet's page, going back to a tab you had scrolled far down is now as quick as opening it. The list used to build again every row above the one you were on.
- On a wallet with thousands of transactions, grouping them by month takes much less work each time its page is drawn.
- The details of a transaction with hundreds of inputs or outputs, its preview before you send it, and a list of addresses unfolded with "Show all" on the Receive screen, now build their rows as you scroll. They used to build them all at once. A screen reader now reads these lists row by row, where it read a whole card in one go.

## [0.2.0] - 2027-01-01

### Added

- When a new version is out, a window opens on the home screen with what is new in it, in one to five lines, and a "Download" button that gets the APK for your phone's processor. It opens once for each version, when you unlock Gerfaut or come back to it, never over another screen nor while the app is disguised. It takes the place of the card at the top of the home screen. The lines are signed with the key of the releases: if the signature is missing or wrong, the window gives the version number alone. "Verify your download", under them, opens the page that says how to check the file.
- "Notify me about new versions", in Settings › About. A notification says that a new version is out, once for each version, even while Gerfaut is closed. The daily check then runs in the background too, still once a day at most, and never while the app is disguised. It starts on if you already get notifications from Gerfaut, and off otherwise. It has an Android channel of its own, "New versions".
- "Include release candidates", in Settings › About, also offers the test versions published before a release. They can have bugs, and Gerfaut names them as release candidates wherever it offers one. It is off by default. The request sent to gerfaut-wallet.com is the same whether it is on or off.
- "Unused addresses only", a switch at the top of the Receive screen, hides the addresses a transaction has already reached, in the External and Change cards. It is off by default. Turned on, it stays on for every wallet, even after you close and reopen Gerfaut. A card left with nothing to show says that every address in it has been used.
- On a wallet with a recovery path, each coin in the UTXOs tab says when that path can spend it, under its address and in the words of the wallet's Policy summary: "Recovery in about 142 days", "Recovery after about 30 days" while the coin waits for its first block, or "Recovery open" behind a check once the wait is over. The coin's sheet shows the same line under the name of the path. A wallet without a timelock keeps its rows as they were.
- Before a restore, the preview says up to which index each wallet's receive addresses will count as handed out, including a wallet you already watch that the restore moves forward. The message at the end names it too, such as "Travel moved up to index 9". A restore already moved those wallets, without saying so.
- The preview of a restore says when you already watch a wallet with the same name, and which ones come back with "Always watch live first" on.
- In the preview of a backup's node settings, a server is marked "without Tor" when its network goes through Tor today and would stop, and "own node" when the backup marks it as yours. A line under the list says what each one changes.
- In Settings › Network, choosing a public server by name while "Through Tor" is on says "This server is reached without Tor. Only Automatic goes through it."
- Timelock alerts, in Settings › Notifications, tell you when a path of a wallet is about to open, such as the recovery path of an inheritance plan. Gerfaut can notify you, mark the wallet in the list with the time left, or move it to the top of the list without touching your own order. Everything is off by default. You choose how many days or blocks count as near, which paths to follow, and reminders closer to the date. Each wallet can have its own settings, or none. The Policy page says what is about to open and lets you mute it until the next reminder, until the path opens, or until another coin gets near. An alert read from a sync more than two days old says when the wallet last synced.
- Gerfaut marks an address "Reused" once at least two transactions have paid it, change addresses included. The mark shows on the Receive screen, on the coins of the UTXOs tab, and under your own addresses in a transaction. The Receive screen says how many there are and what it changes: anyone who knows such an address can link its payments together, and your bitcoin is not at risk. "Show them" lists only those. A payment still in the mempool counts, and one that was replaced does not. A wallet with a single address has no mark, only a line with the number of transactions that paid it. Everything is worked out on your device, without any new request to a server.
- While a transaction waits for its first block, the home screen says under the total what is coming in and what is going out, on a line each. The total already counts both. A payment from one of your wallets to another only shows its fee.
- An eye next to the total hides every amount in one tap, and another tap brings them back. It is the same setting as "Hide balances" in the menu.
- Before a broadcast, Gerfaut warns in red when an OP_RETURN output carries sats, since nobody can ever spend them again.
- Before a broadcast, the preview writes in full, in groups of four characters, each address that is not yours, so you can compare it with your signing device. It used to show only the start and the end.

### Changed

- The button that gets a new version, in Settings › About, now downloads the APK for your phone's processor in your browser. It used to open the download page. The files come from gerfaut-wallet.com, and GitHub keeps the same ones.
- The price no longer comes from CoinGecko, and "Powered by CoinGecko" is gone from every screen and from the price widget. It comes from mempool.space, then from mempool.emzy.de if mempool.space does not answer or if its price is more than 2 hours old, each at its `.onion` address through Tor. For the 23 currencies they do not quote, such as the Indian rupee, Gerfaut converts the price in US dollars at the daily rate from Frankfurter. There is no source to choose anymore in Settings › General, where one line names them. Your currency and your other settings stay as they were.
- The home screen shows the total of your wallets as its largest figure, above a single list with a row for each wallet. From two wallets on, a bar under the total is cut into the share of each, with its icon, its percentage, and its name when there is room for it. Touch a part, or slide along the bar, and the name, the share and the balance of that wallet take the place of the total, while its row lights up in the list. Shares too small for a finger are gathered at the end of the bar, where each touch goes to the next one. Another touch brings the total back. The bar is blank while balances are hidden, and also when two wallets hold the same coin. A timelock alert or a failed sync is written under the wallet it concerns.
- Transactions are grouped by month. The name of the month comes with a scale of its days, with a mark above the line for a day that received and below it for a day that spent.
- The Receive screen writes the address in groups of four characters, so you can compare it with your signing device one group at a time. The enlarged QR code and its address stand on a white sheet. The address used to be written over the page, where it could not be read.
- Amounts grow with the text size of your phone, and so do the tabs of a wallet and the icons beside words. An amount used to shrink until it fit on one line.
- On the Policy screen, a coloured bar shows how much of the wait before a path opens is over, with "Soon" once the end is under the limit of the timelock alerts, 30 days unless you change it, then "Very soon" for the last stretch, 7 days or your longest reminder up to a week. The bar goes from blue to amber, then orange, and turns green once every coin is unlocked. Near the end, if the wait can still be restarted, it says how: sweep your coins to an address of this wallet. An estimated date reads "Unlocks around Aug 15, 2027", without a time. A path that waits for a fixed date or block has the words and the date, without a bar. On the Export screen, a ruler shows which part of the wallet's history the dates you pick cover.
- In "Add a wallet" and on the Broadcast screen, the text field, "Import a file" and "Scan a QR code" share one frame.
- Before you add a first wallet, the home screen lists what Gerfaut can watch: a descriptor, an extended public key or an address. A network without a wallet, while you have some on another one, now says so in its own words.
- In Settings › Wallets, Rename, Icon, Rescan and Remove share one bar under each wallet.
- Long screens scroll under the system's navigation bar instead of stopping above it.
- The Policy screen, the UTXOs tab and the line under a wallet in the list turn a timelock amber under the same limit as the timelock alerts, 30 days unless you change it, then orange when the end is very near.
- When Tor is required and cannot be reached, Settings › Network says what follows from it: "No sync, broadcast, price or update check goes out without Tor."
- A backup that includes the settings carries the timelock alerts too, and the restore preview lists them. A wallet that has alerts of its own, or none, keeps them through any backup, and the preview says so under its name.
- The background check and Live also run for the timelock alerts, and stop once both kinds of notification are off. The Android notification channel is now called "Transactions and timelocks"; what you set on it stays.
- "Check for transactions", in Settings › Notifications, is now called "Check in the background". The choices are the same, and yours stays as you set it.
- A backup whose wallets are all watched already can still bring their receive addresses up to where the other device went, with "Update receive addresses". No wallet is added twice, and nothing else about them changes. When there is nothing to update, the screen says so instead of showing a button that cannot be pressed.
- "Report a problem" in Settings › About now opens gerfaut-wallet.com/issues/android, which leads to the issues of this repository.
- The built-in Tor is arti 0.49, which brings SQLite 3.54.
- Through Tor, live watch, syncs, broadcasts, the price and the update check each use a circuit of their own, and every broadcast takes a new one. Before, the price and the update check could leave Tor by the same relay, which then saw both. All your wallets still sync over the same circuit. With your own Tor, this works as long as it separates connections by SOCKS username and password, which Tor does by default.
- When one wallet cannot be read, the total on the balance widget still adds up the others, without saying that one is left out. The home screen says it, as a wallet not synced yet.
- Over Electrum, a first sync on mainnet downloads much less. Proving an old transaction now takes 63 block headers at most, where it could take 2,016. A wallet with transactions in 149 old blocks reads 0.64 MB of headers instead of 12 MB.
- When all your wallets sync with the same Electrum server, they share one connection instead of opening one each. The more wallets you have, the more time this saves, especially through Tor. The server can then tell that these wallets belong to one person, which it could already guess from connections that followed one another.
- In Settings › About, the update check has a card of its own, "Updates".
- With a large text size, Settings › Network shows one network per line, and the name of a wallet or the summary of a settings section can take two lines.

### Removed

- The iOS target, its CI jobs and the TestFlight workflow.
- The additional app store permission of `APP_STORE_EXCEPTION.md`. The code is under the AGPL-3.0 alone; copies of earlier versions keep the permission they came with.

### Fixed

- On the Export screen, the dates you pick are now days in UTC, like the dates written in the file. They were days of your phone's time zone, so the file could hold a transaction dated the day before or the day after the ones you had picked.
- While balances are hidden, the Broadcast screen no longer gives any amount in its cautions, nor in the answer of a server that refuses a transaction. The UTXOs tab starts with the latest coin instead of the biggest. Hiding the balances also takes away the notifications still on your screen that give an amount.
- Over Electrum, a watched address that showed a spend as a payment received for its change, read that way by an earlier version, is corrected at the next sync.
- On a very active watched address, an older transaction you had loaded could leave the list at the next sync, with the list still shown as complete. It stays now, and when a server cannot prove one, "Load older transactions" reads it again. The balance was right all along.
- When Gerfaut wears its calculator disguise and cannot start, you can take a screenshot of the calculator, as you can when the app is locked. The window is protected again before a wallet shows.
- On a wallet that watches a single address, the list of transactions could skip some of them, without "Load older transactions" to bring them back, when more than a thousand had been confirmed since the last sync. The list now stops where the sync did, and "Load older transactions" reads the rest. A wallet that already has such a gap shows its whole history again once you remove it and add it back.
- Through Tor, the price now comes from the `.onion` addresses of the price sources. The site of mempool.space left most Tor exit relays without an answer, so the price often stayed missing. Without Tor, nothing changes.
- When a Tor circuit fails, or stays silent for 15 seconds, the built-in Tor tries once more on another one, whatever the server. Before, it only did so for a `.onion` server, after 30 seconds of silence, and one bad relay was enough for the price or the update check to fail.
- Over Electrum, a server still catching up with the blockchain could be refused as if it had given a false proof. The old payments it cannot prove yet now stay unconfirmed until it has the blocks.
- Over Electrum, a watched address with a long history could fail to sync on a slow connection, because the server had to send its whole answer before a time limit. That limit now starts again each time a part of the answer arrives, and only the time limit of the whole sync remains.
- At the top of the Policy screen, the sentence could leave out a key a path cannot do without, when the path also asks for some keys out of a group. It now names them all, such as "Key B and (Key C or Key D) can spend once a coin has waited about 1 year." When either of two timelocks is enough, it says "or", where it used to ask for both and count them as keys. The summary on the wallet's page and the ruler no longer give a wait that the other timelock can cut short.
- Before a broadcast, the confirmation says again, in red, when a signature leaves outputs open and whoever relays the transaction can change where the money goes. It also reminds you that the cautions of the preview still apply.
- When you hid your balances, set an app lock or removed a wallet while the widgets were refreshing in the background, the balance widget could show the old state until the next refresh. It now shows the new one.
- After you copy a descriptor or a policy, the message no longer promises that the copy is gone after 1 minute. Android only lets Gerfaut clear it while Gerfaut is in front, so from another app, it is cleared when you come back.
- When a server went silent in the middle of a broadcast, the Broadcast screen said that the network had refused the transaction, although it may have been sent. It now says so, and tells you to sync before you pay again. Broadcasting the same transaction again is safe. When no server could be reached, it says that the transaction was not sent.
- On the Policy page, a timelock set to a date, or counted in time, now opens once a block has passed it. It used to follow the clock of your phone, which can be ahead of the blockchain. The note under the paths says so, and that the network can take an hour or two more to accept a spend. Between two syncs, the time left on a timelock counted in blocks goes down too.
- Leaving the Broadcast screen while a transaction is being sent no longer loses the answer. The screen shows where the send stands when you come back, and a failure is said on the home screen and on the page of each wallet.
- In a restore, a second file picked while the first one was opening could be restored under the list of the first. The buttons now wait.
- Before a wallet's first sync, the Receive screen no longer calls an address unused. It says that the address may already have been used, and to sync before you share it.
- On a very active watched address, switching servers could make an older transaction leave the list when a sync stopped in the middle of a block, because two servers do not always list a block in the same order. "Load older transactions" now reads that block again from its start. The balance was right all along.
- On mainnet, a wrong block height given by one server could make Gerfaut refuse the others until it was started again. The height is now read again in the block itself.
- A restore no longer brings back an address that no key can spend from, which adding a wallet already refuses. The preview names it and says why, and the other wallets are restored.
- After a restore that moves a wallet's receive addresses forward, payments received long ago on those addresses are no longer announced as new.
- Over Electrum, a large transaction could fail to go out on a slow connection, because all of it had to be sent within 20 seconds. That limit now starts again each time the server takes a part of it.
- A wallet name no longer keeps invisible characters that change the order in which it is read, nor line breaks.
- When two wallets hold the same coin and only one of them has seen it spent in a block, the total no longer counts it.
- A transaction replaced by one that pays a higher fee no longer counts in the total beside its replacement, when only one of your wallets has seen the replacement. A payment from one of your wallets to another counts for both as soon as one of them has seen it.
- When two of your wallets hold the same coin, the preview of a transaction takes its amount and state from the wallet that knows more about it. A watched address could replace the amount your own wallet had proven with the one a server gave. Change is marked as change whatever the order of your wallets.
- In the preview of a transaction, the caution about an output too small for most nodes now goes by the type of its address: under 294 sats for P2WPKH, 330 for P2WSH and P2TR, and 546 for P2PKH. It used to show for every output under 546 sats.
- On a watched address, a coin whose amount was already read keeps it when the server refuses to give the transaction that funded it.
- Live could go quiet on a server that runs mempool, such as mempool.space, when your list of addresses changed while the server was refusing the previous one. It now follows the new list right away.
- On such a server, Live no longer drops a working connection when looking up your transactions takes long. All your wallets used to sync again each time.
- The details of an old mining reward could name the wrong block, such as block 486,604,799 for a transaction from 2012. The height now shows only when it is the one of its block.
- In Settings › Network, a Bitcoin address or an extended public key typed as a server and followed by a port is refused for what it is. The message used to repeat it as a wrong host name.
- In Settings › Network, a private key with a typo, or in hexadecimal, is refused as a server, and so is a seed phrase with dots or dashes between its words. They used to pass for the name of a server, which was saved and looked up. The message doesn't repeat them.
- While Live has no server to follow your wallets on, such as when Tor is not ready, the background check syncs them, as it does with Live off.
- An Electrum server saved with an IPv6 address no longer comes back in Settings › Network with its address cut in two, and an IPv6 address typed without brackets can be saved.
- In the preview of a transaction, a long wallet name now ends with "…" inside its label instead of running off the screen.
- Once you leave the welcome tour opened from Settings › About, it no longer opens again when you go back to the home screen.
- In Settings › Network, what a save or a scan said about the server of one network no longer shows under the server of another. When a save is refused after you switched networks, a message names the network it was for.
- In the preview of a restore, a network the backup sets to "Automatic" reads "Automatic · public servers, tried in turn", with "through Tor" when that is the route.
- When a descriptor counts the same key twice, the sentence at the top of the Policy screen says which key is counted twice.
- When a server answers without TLS, or without HTTPS, the test under Save backend first says that, if encryption worked there before, something may be answering in the server's place: keep it on and try another network. Turning it off comes last. For a .onion address, which Tor already encrypts, the advice is unchanged.
- When a restore worked but Gerfaut cannot then switch to the network of the restored wallets, it says they are restored, and on which network.
- In Settings › Network, "This is my node" turns off when you type or scan the address of another server, and comes back with the address you set it for.
- When the PIN or the password could not be checked, the lock screen empties the field, as after a wrong one.
- When you spend several times in a row from another device, the next sync reads all of these transactions at once.
- A coin you spent leaves the balance at the next sync even when more than 50 unconfirmed transactions wait on its address, and a watched address lists the spend.
- On a watched address, a spend shows what it sends, even when an Esplora server leaves out the value of its coins.
- On a watched address, a sync fails when the server is behind what the wallet already holds, and the wallet stays as it was.
- On a watched address, "Load older transactions" stays there until the list holds every confirmed transaction the server counts.
- When one transaction replaces several pending payments and pays for only some of them, Gerfaut says that each of the others is no longer coming.
- When a restore fails after you left its screen, a message says that the backup was not restored.
- One block before a path opens, the Policy screen no longer says that 100% of the wait is over. It stops at 99% until the path is open.
- On a path that mixes a delay and a fixed date, the Policy screen measures the wait that decides when the next coin opens. It could give the share of another one.

### Security

- When Gerfaut locks while a save dialog is open, the transaction history or the backup you were saving is not written, and no empty file is left behind. Save it again once you unlock.
- A notification on its way while you turn the calculator disguise on is taken off the notification shade. The opening of a recovery path is told again once the disguise is off.
- Under the calculator disguise, a file picker, save dialog or share sheet Gerfaut opened leaves you 1 minute to come back before it locks. Settings › Security says so. Without the disguise, you have 10 minutes.
- Under the calculator disguise, the calculator clears itself each time it leaves the screen. A sum under way goes too.
- Turning Tor on, or choosing another server, stops a sync under way at once and starts it again on the new route. The preview of a transaction does the same. A broadcast waits for the server it is talking to, which may already have the transaction, then tries no other server on the old route. They used to finish on the old one.
- The price, the update check and the test of a server also stop when Tor is turned on, turned off or reached another way, and start again on the new route.
- Before a broadcast, a coin already spent in a block only holds the transaction back once that block is proven. Without the proof, the caution gives it as the word of the server, and you can still broadcast. That word used to be enough.
- On mainnet, when a server replaces a block your wallet already holds, below its latest blocks, it must now prove the height of the new block too.
- On a phone set to hide sensitive notifications on its lock screen, the notice that Live stopped is hidden like those of transactions.
- When Gerfaut refuses a file in "Add a wallet" because it holds a private key or a recovery phrase, the text of the file stays out of the field.

## [0.1.1] - 2026-12-06

### Added

- When you turn on New transactions while Check for transactions is Off, Gerfaut asks right away how to check while it is closed: Live, Every 15 min or Off. With Off, it only tells you about a transaction while it is open.
- Under Check for transactions, a line says when the background check last ran, such as "Last background check: 12 min ago". When Android holds the checks back, because you seldom open Gerfaut or its battery use is restricted, an amber line says so, with a button that leads to the fix.
- When the system stops Live and refuses to start it again, one notification says so. Opening Gerfaut starts Live again.
- Tapping a transaction notification opens the wallet it names, on its Transactions tab. When Gerfaut is locked, the wallet opens once you unlock it.
- In Settings › Network, a "Through Tor" switch under the Public API server picker, shown while "Automatic" is chosen and off by default. On, Gerfaut reaches the same public servers at their .onion addresses for syncs, Live watch, the price and update checks, and nothing goes out while Tor is out of reach. A named server stays in the clear and hides the switch.
- A Copy diagnostics button in Settings › About, beside Report a problem, opens a short text to paste into a bug report: the app and core versions, the system, the language, the network, the kind of server, where Tor stands, the script type and sync state of each wallet, and the codes of the last errors. It names no wallet, key, address, amount or server. You read it whole before you copy it, and nothing is sent or written to a file. The button stays after the beta.
- The home screen shows what all the wallets of the network hold together, under "All wallets", above the cards, with its fiat value when that is on. A coin that two wallets watch counts once. It is hidden with the balances, shows a dash until a wallet has synced, and says how many wallets have not synced yet. The balance widget shows the same total.
- A Tor pill next to the logo on the home screen says whether connections go through Tor right now: "Tor on", "Tor 40%" while it connects, "Tor failed", "Tor not started", or "Tor off" when the server is reached directly. It reads what the connection does, not the setting, and a tap opens Settings › Network.
- In Settings › Network, a note under the Backend card says when the public server you chose is no longer offered: "The server you chose, example.org, is no longer offered. Gerfaut tries the public servers in turn until you choose another." It goes away once you pick another server.
- A Privacy policy button in Settings › About opens the policy on gerfaut-wallet.com, which lists every request Gerfaut sends and who receives it.
- In "Add a wallet", a line under "Import a file" says which files it reads: a descriptor, extended public key or address in a .txt or .desc file, a wallet export in .json, or a BSMS record in .bsms.
- On the Broadcast screen, a line under "Import a file" says which files it reads: a PSBT in .psbt, a signed transaction in .txn or .tx, or either one as text in .txt or .hex.
- A wallet can wear the shape of a signing device: the icon sheet has a Devices section with 25 drawings, from sticks and small screens to cards, keypads and self-built boards, beside the seven symbols. The sheet scrolls when the icons do not fit.
- An additional permission under section 7 of the AGPL-3.0, in `APP_STORE_EXCEPTION.md`, to distribute Gerfaut through app stores such as Apple's App Store and TestFlight, as long as the source stays available under the AGPL-3.0.
- The home screen says when its wallets last synced, on a line above the list, such as "Synced 2 min ago · mempool.space". With several wallets, it dates the one synced longest ago. After 30 minutes the line turns amber behind a clock. After a failed sync it reads "Sync failed · last sync 2 min ago" at once. On a wallet's page, the line turns amber after 30 minutes too.
- While Gerfaut is open on screen, it syncs your wallets again every 10 minutes. It used to sync once when it opened, then only when Live heard a transaction. A sync that fails is tried again 10 minutes later.
- On a wallet's page, the wallet's icon sits next to its name. Tap the icon to choose another one, without going through the Wallets settings.
- Settings › Security has a "Lock when away" choice: Immediately, 1 min, 5 min or 15 min, 1 min by default. Turning the screen off still locks Gerfaut at once, and the calculator disguise still locks at every trip away. A fresh launch always opens locked.
- A PIN lock is typed on Gerfaut's own keypad, so the phone's keyboard never sees the PIN. The digits change places each time the lock opens and after a wrong PIN. Turn off "Shuffle the keypad" to keep them in order; with a screen reader on, they always are.
- When you save a backend in Settings › Network, Gerfaut tests the connection and says what it found under Save backend. A server that answers shows its block height and software. One that does not gets the reason and what to change, such as a port that expects TLS or a server on another network. When the server is one of the public ones Gerfaut offers, the advice is what you can do when you do not run the server: check your internet connection, try another network, or choose another public server. "Test again" runs the test once more. It replaces the note that said the certificate of a server that did not answer was unchecked. While a test runs, "Cancel" stops it. The backend stays saved, untested. Editing the form during a test stops it too.
- The Receive screen still opens on the first address no transaction has reached, in a block or in the mempool. If that address may have been shown before, because Gerfaut showed it from any button of the screen, even before a restart, or because an address after it received a payment, a note under it says so, and New address goes to the first address Gerfaut has never shown. Every address the screen shows counts as shown, including one reached with Next address, and a sync watches it.
- A backup now remembers how far each wallet handed out receive addresses. Once restored, on this phone or another device, "New address" never offers one the other side already gave. A wallet you already watch moves up to it too, never back. A backup from an earlier version restores as before, from the first address.
- Before a restore applies the node settings of a backup, it lists the gap limit they set, and marks "in the clear" a server that would be reached without TLS.

### Changed

- On a wallet's page, the state of each transaction sits right after its arrow, so the clocks, confirmation pies and checks line up from one row to the next. On the UTXOs tab, each coin takes a single line, with its state, its address cut in the middle and its amount, so about twice as many coins fit on screen. A tap opens a sheet with the full outpoint and address, each with its copy button, the state, the age and the value.
- Movement across the app follows one set of timings and one curve. Sheets, menus, tabs, switches and the theme change at the same pace, nothing bounces, and screens that load, sync or show a note fade in place instead of jumping. A toast rises into place and stays above dialogs, never above the lock. A refused PIN turns its dots red and the phone vibrates once. With "Remove animations" on, nothing slides or spins.
- In Settings › Network, the TLS switch of "My own Electrum server" now follows the port you type, until you set it yourself. Port 50001 turns it off and 50002 turns it on. An .onion address on another port turns it off too, since Tor already encrypts the connection. A line under the switch says why it moved. A server you saved or scanned keeps its own setting. The line under the form no longer suggests the Tor card tests your server. That card tests Tor, and Save backend tests the server.
- The update check asks gerfaut-wallet.com for the latest version instead of the GitHub API, and "View release" and "Get" open the download page of gerfaut-wallet.com. When a newer version is out, Settings › About says "Gerfaut 0.1.2 is available." with that version, as the desktop does. When the check fails, it says "Could not check for updates." Version 0.1.0 still asks the old GitHub address, which no longer answers, so it never learns that a new version is out. Install this one by hand from gerfaut-wallet.com/download, once, and Gerfaut tells you about the next ones.
- Gerfaut's source code now lives at github.com/gerfaut-dev, and "Report a problem" opens its issues there.
- The App lock hint now says that a file picker or share sheet Gerfaut opens does not count as being away, as long as you are back within 10 minutes.
- On the Policy page, the pill of a path under a relative lock keeps to the count, such as "1 of 3 coins unlocked". How long the next coin waits stays on the "Next coin" line, which reads "known after the first sync" until the wallet has synced once. Coins one block away from unlocking get a line of their own, such as "1 waiting for a block". The pill used to say all of it at once, often on 2 lines.
- The balance widget dates the wallet synced longest ago, as the home screen does. It used to date the most recent sync, so with several wallets an older balance could sit under a fresh date. The block height widget still dates the sync its height comes from.
- On a wide window, like a tablet or the inner display of a foldable, each screen keeps its content 640 points wide and centred. Rows and buttons no longer run from one edge to the other. Phones held upright lay out as before.
- When you move through the app with a keyboard, buttons, choice lists, menus, switches and the address chip show a 2 px focus ring. Tooltips now use the app's own colours.
- On the last step of Add a wallet, Back and Add wallet stay at the bottom of the screen, above the keyboard.
- Hints that repeated a title or the line next to them are gone, so the screens carry less text.
- On a wallet's page, the Transactions and UTXOs lists sit on a surface of their own. Address and direction chips stand out from the page behind them.
- In the Wallets settings, each wallet is a row under a hairline, where it used to be a card inside the card. Its 4 actions sit in a grid of 2 columns.
- A button with a label that cannot be pressed yet is drawn hollow, with a thin edge and its label in grey. Faded to half strength, its label was too pale to read.
- In the Transactions list, a transaction under 6 confirmations shows a small green pie, one sixth filled for each confirmation. From 6 on it shows a grey check, and a pending transaction keeps its amber clock. A screen reader says "3 of 6 confirmations".
- In the UTXOs list, the same mark beside the amount replaces the green "Confirmed" pill of each row. A coin now counts its own confirmations: the clock while it waits, the pie under 6, then the grey check.
- On a transaction's page, the pill shows the pie next to its count under 6 confirmations.
- A closed list shows the chosen value alone. The line that says what the choice does stays in the open list, where it reads whole.
- In the Wallets settings, the gap limit is set as a figure against the right edge, and its explanation takes the whole width of the card under it.
- Icons that were 13, 15 or 18 px are now 12, 14, 16 or 20 px. Between the elements of a row, a card or a list, gaps of 6 or 10 px are now 4 or 8 px.
- In a list opened from the bottom of the screen, the choices line up with the title of the list.
- Going from one screen to the next takes a quarter of a second, about half what it took. The new screen fades in and settles from a short way to the side.
- A press tints a row, a menu entry or an icon button evenly. The ripple that spread from under the finger is gone.
- A choice between 2 or 3 short options, such as the unit, the theme or the kind of lock, sits on one line. The fill slides to the option you pick, with a tick under the finger. On a narrow screen or at a large text size, the options stack as before.
- A switch has a flat track and a knob that keeps its size, as on the desktop. Flipping one gives a tick under the finger.
- A dialog rises a few pixels as it fades in.
- Once a page scrolls, a thin line separates it from the header.
- On a wallet's page, the sync status sits inside the balance card. In the Transactions list, the line between 2 rows starts after the icon.
- On the home screen and in the Wallets settings, the icon of a wallet sits in a small rounded square.
- On a wallet's page, the balance card scrolls away with the Transactions or UTXOs list, and the tabs stay under the title. Each tab keeps its place in its list.
- An address, a transaction ID or a key cut short is cut with one ellipsis character, "…", as everywhere else in the app, instead of three dots.
- A reason given on its own, such as why a wallet or a transaction is refused, starts with a capital letter and ends with a full stop. A server name that opens it keeps its case.
- Under "Automatic" in Settings › Network, the hint says that public servers are tried in turn, and that with Live watch on, syncs go first to the server it listens to.

### Fixed

- With a keyboard plugged in, moving the focus no longer draws a lime frame around the whole screen that stayed until Gerfaut closed. The focused button or row still shows Gerfaut's own focus ring.
- When the background check finds a transaction while Gerfaut sits in the background, the transaction and the new balance are on screen as soon as you come back. They used to show only after a sync from the app, by hand or 10 minutes later, and that sync sent no notification because the check had already told you.
- The Tor card in Settings › Network says whether your connections go through Tor right now, in the words the home screen's Tor pill reads out, such as "Connections go through the built-in Tor." or "Your server is reached directly, without Tor." It used to say "Running through the built-in Tor." whenever the built-in Tor was up, even once the server in use no longer went through Tor, such as after you turned "Through Tor" off. The card and the pill read it again as soon as a setting is saved, and a count of Tor starting no longer stays on screen once Tor is up.
- After a restore, a payment to an address handed out on the other device, or a little past it, shows at the first sync. A rescan reads those addresses too. Before, the payment only showed at the next sync.
- Over Electrum, a watched address now fails to sync when its server lists the transaction that paid a coin you spent, then refuses to send it. Before, the spend showed as a payment received for its change.
- Over Electrum, a server that answers out of order and refuses one request no longer fails the sync with "unexpected response". The transaction it will not prove shows as unconfirmed.
- Turning the calculator disguise on or off no longer closes Gerfaut to the home screen. The app opens again under its new face, locked: on the calculator when the disguise goes on, on the lock screen when it comes off.
- Turning the calculator disguise on or off no longer leaves both icons on the home screen when Gerfaut closes halfway through the switch, or when Android refuses to finish it. At the next start, Gerfaut keeps the icon you opened it from, or the one you asked for when you open it from a widget or a notification, and removes the other. When the switch fails, the app comes back with the icon it had before.
- A wallet added or restored while Gerfaut was syncing every wallet now syncs as soon as that sync ends, and reads "Syncing…" until then. It used to wait for the next sync, 10 minutes later, and showed "Never synced" and a zero balance in the meantime.
- A button that says it is working, such as "Add wallet" turning into "Adding…", now fades its old label into the new one and keeps its width. The label used to change at once, and the button grew or shrank with the word.
- When the price source fails, amounts keep their fiat value with the last price, for up to 6 hours. Settings › General shows its age next to the rate under Price source, such as "updated 4 min ago". It used to take the fiat value off every amount at the first failed request, and show "The price source did not answer." in orange.
- The last price survives a restart: opened without network, Gerfaut shows amounts in fiat at once with the price it had, for up to 6 hours, its age under Price source. It used to show no fiat value until the price source answered.
- A single failed price request is no longer shown. After a second one in a row, a note under the price says what happened and what to do, such as "CoinGecko is not answering. Amounts use the last price until it answers. You can also switch to mempool.space.", with a "Try again" button. When the source limits requests, the note says when Gerfaut asks again, and has no button.
- Gerfaut asks a failing price source again after 1 minute, then waits longer each time, up to 30 minutes, and follows the wait the source names.
- "Powered by CoinGecko" stays under the prices while the "More" menu is open. Opening the menu used to hide it.
- In the dark theme, a received transaction keeps the square behind its arrow in the Transactions list.
- The Network, Wallets and Security settings show "Loading…" until the settings are read, and "Try again" if the read fails. On a locked phone, the app lock switch no longer reads off for a moment.
- The Policy page and the CSV export say when their data could not be loaded, and offer "Try again".
- The Broadcast page no longer shows raw app errors, and its "Ready to broadcast" pill goes away once the transaction is sent.
- On the Broadcast screen, a status check that fails after an earlier answer now says "Could not check", with the error and the time and content of the last answer. It used to keep the previous status, such as "Waiting to be mined", and show the error nowhere.
- When the vault fails to save a setting, the setting goes back to the value the vault still holds instead of showing a choice the background checks and Live never see. This covers new-transaction notifications, background checks, Live, notification details, widget balances, the unit, the fiat display and the theme. Hidden amounts stay hidden. Live and the background check also wait until the vault has saved the setting before they start.
- A wallet whose last sync failed still says so after Gerfaut restarts, instead of "Synced" with an old time. A sync that Live starts on its own shows "Syncing…" while it runs.
- Leaving the app for a moment while the QR scanner starts, for a permission prompt or the notification shade, no longer leaves it on "Starting the camera…" once you come back.
- An address cut to fit its chip shows its last character whole. The chip used to fade it, most often on a narrow phone.
- On a narrow phone, the amount of a transaction's input or output goes under its address, so the address keeps both of its ends. The Broadcast preview does the same.
- On a narrow phone, a transaction row shows the time under the date. It used to cut the time off. A pending transaction's ID is cut in the middle and keeps both of its ends.
- In the transaction diagram, an amount is drawn at its full size, under the icon. A label too long for its box shrinks, where it used to lose its last character to a fade.
- On a narrow phone, the labels of the transaction diagram have more room in their boxes and shrink less.
- On the Policy page, the wallet's name reads as you wrote it. It used to be set in capitals.
- A transaction with an input whose final signature field is present but empty reads as not yet signed. It used to read as ready to broadcast, and no node would take it.
- A mining reward paid to a watched address counts as immature until its 100th confirmation, as it already did in a descriptor wallet.
- On the Receive page, an address that takes 2 lines splits into 2 halves of the same length, here and under the enlarged QR code. It used to leave a few characters alone on the last line.
- A status pill whose text takes 2 lines, such as a coin count on the Policy page, keeps the rounded corners of a one-line pill, and its icon sits by the first line. It used to swell into an oval.
- In Add a wallet, what Gerfaut refuses, such as a private key, is written in the colour of the text beside a warning icon, as on the Broadcast screen. It used to look like the grey hint under the field.
- While a wallet syncs for the first time, its page shows a dash in place of the balance, as on the desktop app. Its lists say "Syncing…" where they used to say the wallet had no history, and the card no longer says "Not synced yet." above "Syncing…".
- On the home screen, the card of a wallet that syncs for the first time shows the same dash in place of its balance, where it used to show 0. A screen reader says "Syncing…". If that sync failed, the dash comes back while Gerfaut tries again, and the card keeps its "Sync failed" line.
- On the balance widget, a wallet that syncs for the first time shows the dash too, and the total adds up the other wallets. When every wallet is in its first sync, the total is a dash as well, and the balance and network widgets say "Syncing…" where they said "Not synced yet".
- On a transaction's page and in the Broadcast preview, an OP_RETURN message too long for its row is cut in the middle, so both of its ends show. It used to lose its end behind "…".
- An OP_RETURN message cut on an emoji keeps the emoji whole. It used to show a broken character.
- On the Policy page, a primary path says "Spendable" only once one of its coins is unlocked.
- In a transaction's diagram, a box that folds several outputs is marked as yours only when every output in it is.
- When the lock comes down again while your PIN or password is being checked, the lock screen asks again without saying it was wrong.
- In the dark theme, the square behind the icon of an OP_RETURN output, on a transaction's page and in the Broadcast preview, has a faint amber tint, as on the desktop app. It used to take the colour of the card and disappear into it.
- In the dark theme, a confirmation such as "Copied" shows in a dark box with light text and a thin edge, as on the desktop app. It used to be a light box.

### Security

- Another app can no longer hand Gerfaut arguments when it opens it. A release build drops the extras of the intent that starts it, and its main screen is reached only through the launcher icons. Gerfaut now also drops the address, the clip data, the selector and the action such an intent carries, in every build: it opens as from its icon. The one exception is a tap on one of its own transaction notifications, which opens that wallet once you unlock, and only once: a tap whose extras weigh more than 1 KiB, or one replayed from the recent apps, opens nothing.
- The home-screen widgets take updates from the system only. Other apps can no longer reach them.
- With an app lock, Gerfaut's window is hidden from screenshots and the recent apps from its very first frame. It used to show until the vault was read.
- When Gerfaut cannot tell whether the calculator disguise is on, it acts as if it is, and background notifications stay quiet.
- In Settings › Network, "No TLS" shows under the form as soon as it describes a server without TLS, before you save it.
- A transfer from one phone to another no longer copies Gerfaut's data. Android 12 and later make that copy even with backups turned off, so every data domain is now excluded from it, the vault included.
- An Esplora server on plain `http://`, other than a `.onion` one, now carries the same "in the clear" warning as an Electrum server without TLS: what Gerfaut asks it and what it answers travel unencrypted.
- A release build no longer writes debug messages to the system log.
- The release build checks the hash of everything it downloads before running any of it: every Gradle module, the Android SDK packages, the NDK, CMake, the Rust toolchain, the Dart SDK and the whole Flutter cache, down to the packages of the Flutter tool itself. Ubuntu packages come from a dated snapshot of the archive, and Dart packages only at the versions and hashes of the lockfiles. Then the APKs are compiled with no network at all.
- Gerfaut no longer takes the height of a block on a server's word. The work of a block proves it was mined, not where it sits, so a server could serve real blocks at heights of its own and make a payment look deeper than it is. On mainnet, the height of every server tip, and of the block of every confirmation that no checkpoint vouches for, is now proven by the block's own coinbase.
- A wallet that a server fooled with heights too high is repaired by the next server whose latest block is recent. A server that is far behind, with an old latest block, is refused and changes nothing in the wallet.
- An Electrum certificate that has expired, is not valid yet or was issued for another host is refused with that reason. It used to read as a certificate nobody vouches for.
- The build compiles only a revision of gerfaut-core that its main branch has reached. GitHub serves any commit of a fork by its hash, so a pinned hash alone could point at code that was never merged.
- Removing a wallet takes its notifications off the screen. The ones already posted used to stay on the lock screen, naming the wallet and its amounts. The notifications of your other wallets stay.
- Removing a wallet also deletes the history and backup files left in the cache for sharing, which could still hold its name or its transactions for up to an hour, and it forgets where its sync stood.
- Removing a wallet takes the transactions you broadcast that touch it off the Broadcast screen. They used to stay in its list until Gerfaut was closed.
- The built-in Tor client is arti 2.8.0, with its security fixes.

## [0.1.0] - 2026-10-21

The first release: Gerfaut for Android, as a public beta.

Gerfaut watches bitcoin wallets it cannot spend from. There is no key generation, no seed handling and no signing anywhere in the code, and no Send button in the interface.

### Added

#### Watching a wallet

- Watch a wallet from what you already have: a descriptor, an extended or single public key, a plain address, a multisig setup, a BSMS record or another wallet's export file. Paste it, pick a file, or scan its QR code, static or animated. A long animated code reads as fast at its last frame as at its first.
- Gerfaut works out the format on its own and shows what it understood, with the first address, before it stores anything. A private key is refused, with a sentence that says what to bring instead.
- Watch several wallets on mainnet, signet, testnet4 or regtest. Hold a wallet card and drag it into the order you want, on the home screen and in the settings.
- For each wallet: the balance, the transaction history and the UTXOs, with one action to hide every amount on screen.
- Receive addresses with their QR code. Receive offers only addresses nobody has paid yet, a fresh one after every sync, up to 200 past the next unused one, and the gap limit warning counts the unused addresses in a row.
- A Policy page for every wallet: what the descriptor allows, branch by branch, primary paths first, with each timelock counted down in blocks and in days. A branch open now shows in green, and one that opens within 30 days in amber. Its Descriptor section shows and copies the whole wallet as one multipath descriptor, with `/<0;1>/*`.
- Export the history of a wallet as CSV, filtered by date and direction, to a file or through the share sheet.
- Home screen widgets for the price, the balance (hidden by default) and the block height.

#### Broadcasting a signed transaction

- Broadcast a signed transaction or a PSBT, read back in plain language before it goes anywhere. When no backend could confirm a coin it spends and only the PSBT declares its amount, Gerfaut marks the amounts and the fee "as the PSBT claims" and says what to check before sending.
- A signature that leaves the outputs open (SIGHASH_NONE or SIGHASH_SINGLE) gets a red warning: whoever relays such a transaction can send that money elsewhere. A transaction the network is sure to refuse, such as one that spends a coin already spent in a block, reads "Will be refused" and cannot be sent.
- On a PSBT still missing signatures, the fee rate reads "≈ … once signed", the rate it pays once your signing device has signed it. A transaction already waiting in the mempool reads "Already in the mempool" and can go out again, which does no harm.

#### Talking to the chain

- Public servers by default, or your own node over Electrum or Esplora. A self-signed certificate is shown and trusted once, then refused if it ever changes.
- A Tor client built in, so a `.onion` backend works with no Orbot installed. While "Test the connection" starts it, the Tor card shows its progress. When a `.onion` server stays silent for 30 seconds, the built-in Tor opens a second route to it alongside the first one, and Gerfaut uses whichever answers.
- A sync downloads only what a wallet lacks, so a payment that Live notices costs a few kilobytes. Gerfaut reads a wallet in full when the vault opens and once a day. Past the last used address, a sync asks the server about as many unused addresses as the gap limit, and no more.
- A "This is my node" switch under the address of your own server, in Settings › Network. Turned on, it lets Live follow up to 20,000 addresses, against 2,000 otherwise. Leave it off for a server you do not run: it would refuse most of them and learn every one.
- With Live on and the Automatic backend, syncs, transaction previews and broadcasts go first to the operator Live talks to, Blockstream on mainnet, so a single operator sees your addresses. When Gerfaut opens, the first sync waits up to 20 seconds for Live to connect.
- A preview or a broadcast moves to another server only when one cannot be reached. When a node refuses a transaction, Gerfaut asks no other and shows the node's own words.
- A server that is down while another one answers goes to the end of the list for 5 minutes, then twice as long each time it fails again, up to an hour. When the server Live talks to sees no new block for 2 hours, Gerfaut compares it with another server of the same operator, and Live moves there if it lags 2 blocks or more.

#### Getting told when something moves

- "Check for transactions", in Settings › Notifications, syncs your wallets while Gerfaut is closed, every 15 minutes, every hour or every 6 hours, and posts a local notification when a sync finds something new.
- Live, another choice under "Check for transactions", keeps a connection open to the backend your syncs already use. It tells you when a transaction reaches the mempool, then again at its first confirmation: within seconds from an Electrum server, later from an Esplora server, which Live polls, going through every address in turn.
- Live runs with the app closed and comes back after the phone restarts, behind the small permanent notification Android requires, which has a "Stop" button. A check every 15 minutes stays scheduled for whenever Android stops Live.
- Before Live starts, a sheet explains what it does and what the server learns, then asks for the battery exemption, which you can refuse. On a Xiaomi, Redmi, POCO, Huawei, Honor, Samsung, OnePlus, Oppo or realme phone, it also lists the switches to turn on in the maker's battery manager. A button opens Gerfaut's app info page.
- Each transaction is announced once when it appears and once when it confirms, whichever part of the app saw it first, in the same words as on the desktop. A fee bump brings no second notice. An incoming payment that leaves the mempool with nothing in its place gets one more notice saying it is no longer coming. Past 3 transactions in one wallet at once, one line counts the rest, and notices stop at 20 a minute. If Gerfaut cannot word a notice, it still posts one, with no wallet and no amount, that says more is waiting in the app.
- "Show wallet and amount", a switch in Settings › Notifications, decides whether a notification names the wallet and gives the amount. It is on by default and applies whether the app is locked or not. Turned off, a notification only says what happened, as in "New transaction · pending", and hidden balances keep the amount out either way.
- When Android stops letting Gerfaut's notifications through, Settings › Notifications says so in amber, with a button to the system settings. Live waits meanwhile and starts again once they get through.
- When Live cannot follow every address, Settings › Notifications says how many addresses of how many wallets wait for the next sync, and how to lift the limit. Each wallet shows "Live", "Partly live" or "At next sync" on its card, on its page and in Settings › Wallets, and "Always watch live first", under Settings › Wallets › Advanced, picks the wallets Live follows first.
- When a server takes only part of your addresses, Live asks it again for all of them a day later, or an hour later when it took none. On your own node, when the server itself refuses addresses, the note names the server setting that lets it follow more.

#### Keeping it yours

- An encrypted backup file, and the same backup as an animated QR code, so another device gets your wallets with no server in between. The export page asks for a passphrase of several words, since a copied file can be guessed offline, and can add your node settings. The restore page lists what the file will put in place, wallet by wallet and node setting by node setting, before it writes anything, and never replaces a certificate you already accepted. A wallet whose keys belong to another network says which one. A wrong password, a file that is not a Gerfaut backup and a backup made by a newer Gerfaut each get their own sentence, so Gerfaut never blames a password that was right. A wallet Gerfaut cannot watch stays on the restore list, unticked, with the reason, and the confirmation names it once the others are restored.
- The vault stays out of Android's own backups and device-to-device transfers: it leaves the phone only as a Gerfaut backup, sealed under your password.
- A vault this phone cannot open, such as one restored without its key, is never overwritten. Gerfaut sets it aside under another name and offers to start over, with the restore page first.
- Fiat value beside the balances and the transaction amounts, in the currency you pick, from mempool.space, the default, or CoinGecko. With CoinGecko, "Powered by CoinGecko" shows once on each screen that uses its prices, and on the price widget. No price source hears from Gerfaut until you turn "Fiat value" on or place the price widget. A wallet on signet, testnet4 or regtest shows 0 in your currency, since test coins are worth nothing.
- Amounts in BTC or in sats, and a light, dark or system theme.
- A PIN or password lock with biometrics. Attempts slow down after 3 tries and stay slowed after a restart, and coming back from a file picker, a save dialog or a share sheet more than 10 minutes after it opened asks for the lock again.
- Only a biometric that Android rates as strong opens the lock. On a phone whose face or fingerprint unlock is rated weak, the switch stays greyed out and says why. When the fingerprints or faces on the phone change, biometrics stop opening Gerfaut until you turn them on again.
- A calculator disguise for the icon. While Gerfaut is disguised, it posts no notification, Live stays off and no update check goes out. From Android 13, the recent apps keep no picture of Gerfaut while it is disguised. The sheet that turns the disguise on also says what Android keeps: an older thumbnail below Android 13, and Gerfaut's earlier notifications in the notification history, if you turned it on.
- A notice on the home screen when a newer release is out, with a button to the release page and a "Later" button that closes it for that release. Gerfaut asks GitHub at most once a day, when you open it, the first time a day after you first opened it, and never announces a pre-release. Settings › About turns the automatic check off.
- Settings › About marks a 0.x version as a beta, with a "Report a problem" button that opens the issues of this repository. The first page of the welcome tour says that Gerfaut is in public beta.
- One APK per processor architecture, so a phone downloads only the code it runs. Gerfaut installs on a phone without a camera, and scanning stays optional.
- TalkBack names every switch, field and checkbox and reads errors aloud, and everything you can tap has a touch area of at least 48 by 48 dp.

### Security

- The wallet list is stored encrypted, under a key that Android's secure storage keeps apart from the vault.
- Gerfaut marks a descriptor or a policy you copy as sensitive on the clipboard: Android shows no preview of it and keeps it out of its history. Gerfaut clears it from the clipboard a minute later, unless you copied something else since. If Android closes Gerfaut within that minute, Gerfaut clears it the next time it opens.
- A server cannot make up a confirmation. Gerfaut checks that the transaction is in the block the server names and, on mainnet, that the block carries the work the network asked for. Over Electrum, a confirmation in an older block must also link to the checkpoints built into Gerfaut. When no other server answers in place of one whose proof does not hold, the sync says that a server sent a false proof, whether you started it, it covered every wallet or Live started it. Over Esplora, a confirmation from before March 2014 must also link to the checkpoints, and every block height a server gives must carry the work of its block. A server cannot take a confirmation away either: to replace a block that holds one, it must send the headers of its new chain, each linked to the one before and, on mainnet, carrying the work of its height.
- When one of your nodes is a `.onion` address, the price and the update check go through Tor, on any network, and Gerfaut sends neither when Tor is out of reach. Neither the price widget nor the automatic update check starts Tor for itself. When the check finds no Tor running, the day does not count, and it asks again the next time Gerfaut comes back on screen.
- The built-in Tor client is arti 2.7.0, with its security fixes. A relay can no longer fill memory through half-closed streams, and a directory mirror can no longer do it through the consensus it sends, or stall Tor by holding back its answer.
- While an app lock is set, the balance widget shows no wallet name and no amount, and "Show balances on widgets" stays greyed out.
- Under the calculator disguise, a vault that fails to open shows the calculator, not Gerfaut's error page.
- Gerfaut refuses a file far too large to be a wallet, a transaction or a backup, and an animated QR code that announces more than 5,000 parts.
- A history or a backup you share reaches only the app you pick in the share sheet. Gerfaut deletes its copy from the cache an hour later, or when it next starts.
- From Android 12, Android hides the windows other apps draw over Gerfaut, so none can cover what a button does.
- A release build writes no error text to the system log, where it could quote an address.
- Every release carries a `SHA256SUMS` manifest signed with minisign. CI builds the APKs unsigned, and the author signs them on his own machine, so the release key never reaches GitHub.
