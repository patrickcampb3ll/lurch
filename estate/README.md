# Build Lurch, share in it

> **Opening soon.** Bounties start when Lurch LLC is formed. Until then none are offered, and nothing can be earned.

**10% of what the company earns for its owners is set aside for the people who build Lurch.** It's divided into 10,000 plots of 0.001% each. You earn them with accepted pull requests.

1. **Pick an issue with a bounty.** The number of plots is fixed and set aside for it.
2. **Send a pull request,** write the issue's number after *Issue with the bounty:*, and tick *I claim the plots*. The first one accepted earns them.
3. **Your name goes in the [ledger](will.jsonl)** and you get [an agreement](AGREEMENT.md) to sign.
4. **After 90 days they're yours for good,** unless the work had to be taken out again.

| Size | Plots | Share | For |
|---|---|---|---|
| small | 1 | 0.001% | a small fix, a false alarm put right |
| medium | 5 | 0.005% | a real improvement, with tests |
| large | 25 | 0.025% | a new protection |
| critical | 100 | 0.1% | a way past Lurch, found and closed |

**Early work earns more.** Each time 2,500 plots are earned or promised, new bounties are worth half as many, but at least one. When all 10,000 are gone, no more are made.

## What a plot gives you

A signed promise from the company:

- **Profits:** your share of every profit paid out to the owners.
- **A sale:** your share of the price, above what the company was worth on the day your plots went in the ledger.
- **Real shares** if the company becomes a corporation.

Until then you don't own a piece of the company, and there's no vote. You can't sell a plot, but your heirs can inherit it, and it stays yours when you stop contributing. Payments are taxed as income. It may turn out to be worth nothing.

## Don't trust us, check

- **It pays by itself.** When your pull request is merged, GitHub writes your line in the ledger. Nobody has to remember to.
- **Every line is chained** to the one before it by its fingerprint. Change one, and all after it break.
- **You get a receipt** as a comment on your pull request, which GitHub also emails you. If your line, or any line before it, is ever changed or removed, the receipt proves it.
- **Each state is stamped** in [Sigstore's public log](https://docs.sigstore.dev/logging/overview/), which we can't edit.

Check all of it:

    python3 estate/will.py check
    python3 estate/will.py receipt <line> <fingerprint>
    gh attestation verify estate/will.jsonl --repo patrickcampb3ll/lurch

**What still takes trust:** the maintainer decides what is merged, the company has to exist and sign, and it has to pay. No ledger can do that. The signed agreement is what holds the company to it.

## Rules

- A plot counts once you and the company have signed the agreement. Payments under $25 wait until they add up.
- People only, not companies or bots. Using an AI agent to write the code is fine.
- You must be old enough to sign, and live where the company may pay you. Ask first if you're unsure.
- The signed agreement needs your real name. The ledger shows only your GitHub name.
- A claim on an issue the work didn't solve goes back, within the 90 days. No plots for copied work, or for work that weakens Lurch. The maintainer decides what is merged, and can't earn plots.
- A bounty can be ended, but it can still be earned for 30 days after that.
- Your code stays under the MIT licence. If the terms change, plots already in the ledger keep theirs.
