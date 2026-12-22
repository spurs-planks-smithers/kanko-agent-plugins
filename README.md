# Kanko for Devin

Load an ended Kanko round in Devin Local on the Mac where it was saved. You need the direct download of [Kanko](https://getkanko.com/) 1.2.3 or newer, Apple silicon and macOS 26 or newer. The App Store copy and ordinary Devin Cloud sessions are not supported.

## Install and load a round

1. Sign in to the [Devin CLI](https://docs.devin.ai/cli) on your Mac.
2. Install the plugin:

   ```sh
   devin plugins install --local 'https://github.com/spurs-planks-smithers/kanko-agent-plugins.git#devin'
   ```

3. Finish a round in Kanko. Start a new local Devin CLI or Devin Desktop session and run `/kanko:round`.

You can also install from **Customize → Plugins → Add plugin → From repository**: enter `spurs-planks-smithers/kanko-agent-plugins` and use `devin` as the subdirectory. Start a Devin Local session on your Mac to load your round.

The reader does not write files, open a network connection, or rebuild your prompt. When you run the command, Devin receives the saved prompt, image paths, and screenshots you ask it to load. Use a round you are comfortable sharing with Devin. See [Kanko privacy](https://getkanko.com/privacy) and [support](https://getkanko.com/support).
