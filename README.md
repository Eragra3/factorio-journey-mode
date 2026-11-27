# factorio-journey-mode

A small Factorio mod which works similar to Terraria's Journey Mode. It lets players track and visualize their research progress across items and fluids in the game, providing a dashboard-style view of what they have unlocked and what still remains.

## How it works

This template uses **semantic-release** to automate changelog generation as well as packaging and releasing of the mod. To make this possible you need to follow a commit message convention (conventional commits with types like `feat`, `fix`, `perf`, etc.).

Packaging and releasing to the Factorio Mod Portal is done with an [official plugin](https://github.com/fgardt/semantic-release-factorio).

## Setup

1. Add a Factorio token as a GitHub Actions secret (with `Upload Mods`, `Publish Mods` permissions)
2. Swap out the LICENSE to your own liking and populate info.json with correct values
3. Add the corresponding text into locale/en/locale.cfg
4. Add a thumbnail.png to the root of the repository