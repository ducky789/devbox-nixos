# devbox

Claude Code を常時動かして開発するための、画面なし（CLI のみ）の NixOS マシンの設定です。操作は Claude Code の Remote Control で、claude.ai/code か Claude アプリから行います。

| ファイル | 内容 |
|---|---|
| `flake.nix` | 入力（nixpkgs 26.05、claude-code-nix）とマシン `devbox` の定義 |
| `flake.lock` | 入力のバージョンの固定 |
| `configuration.nix` | システムの設定すべて |
| `claude/` | `~/.claude` にリンクされる Claude Code の設定（`settings.json`、`CLAUDE.md`） |
| `hardware-configuration.nix` | リポジトリにはない。インストール時にそのマシンで生成する |

前提：UEFI で起動するマシン、有線 LAN（DHCP）、ディスク1台をまるごと使う（中身はすべて消える）。

## 1. インストール用 USB メモリを作る（今使っている PC で）

1. NixOS 26.05 の minimal ISO をダウンロードする。

   ```sh
   curl -L -o nixos-minimal.iso https://channels.nixos.org/nixos-26.05/latest-nixos-minimal-x86_64-linux.iso
   ```

2. USB メモリを挿し、`lsblk` でデバイス名（例：`/dev/sdb`）を確かめる。サイズで見分ける。**間違えるとそのディスクが消える。**
3. 書き込む（`/dev/sdX` を確かめたデバイス名に置き換える。`sdb1` のような番号付きではなく `sdb`）。

   ```sh
   sudo dd if=nixos-minimal.iso of=/dev/sdX bs=4M status=progress conv=fsync
   ```

## 2. 開発するリポジトリとログイン情報を USB メモリに入れる（今使っている PC で）

インストール用とは別の USB メモリ（FAT32 か ext4 でフォーマット済み）を挿し、`lsblk` でマウント先を確かめてから：

```sh
USB=/run/media/sam/USBの名前           # 実際のマウント先に置き換える
SRC=~/開発するリポジトリのフォルダ         # 実際の場所に置き換える
git -C "$SRC" bundle create "$USB/project.bundle" --all
cp ~/.claude/.credentials.json "$USB/claude-credentials.json"
sync
```

- `project.bundle` はリポジトリの全履歴を1ファイルにしたもの。`target/` などコミットしていないものは入らない。
- `claude-credentials.json` は Claude Code のログイン情報。新しいマシンにはブラウザがなく `/login` の URL を開きにくいので、これを持っていく。**他人に渡さないこと。** 使い終わったら USB メモリから消す。

## 3. USB メモリから起動する

1. BIOS/UEFI の設定で：起動モードを UEFI にする、Secure Boot を無効にする、USB メモリから起動する。
2. 起動メニューで NixOS を選ぶ。ユーザー `nixos` で自動ログインしたシェルになる。
3. root になる。

   ```sh
   sudo -i
   ```

4. 日本語配列のキーボードなら配列を切り替える（US 配列なら不要）。

   ```sh
   loadkeys jp106
   ```

5. 有線 LAN がつながっているか確かめる。応答が返れば OK（`Ctrl-C` で止まる）。

   ```sh
   ping -c 3 nixos.org
   ```

## 4. ディスクを分ける（パーティション）

1. インストール先のディスク名を確かめる。NVMe なら `/dev/nvme0n1`、SATA なら `/dev/sda` など。サイズで見分け、インストール用 USB メモリと取り違えないこと。

   ```sh
   lsblk
   ```

2. ディスク名を変数に入れる（以降のコマンドはこれを使う）。

   ```sh
   DISK=/dev/nvme0n1
   ```

3. GPT で2つに分ける：起動用（1 GiB、FAT32）と残り全部（ext4）。**ディスクの中身はすべて消える。**

   ```sh
   parted $DISK -- mklabel gpt
   parted $DISK -- mkpart ESP fat32 1MiB 1GiB
   parted $DISK -- set 1 esp on
   parted $DISK -- mkpart root ext4 1GiB 100%
   udevadm settle
   ```

4. フォーマットしてラベルを付ける。ラベル `BOOT` と `nixos` は `configuration.nix` がこの名前でマウントするので変えないこと。

   ```sh
   mkfs.fat -F 32 -n BOOT /dev/disk/by-partlabel/ESP
   mkfs.ext4 -L nixos /dev/disk/by-partlabel/root
   udevadm settle
   ```

5. マウントする。

   ```sh
   mount /dev/disk/by-label/nixos /mnt
   mkdir -p /mnt/boot
   mount -o umask=077 /dev/disk/by-label/BOOT /mnt/boot
   ```

スワップ用のパーティションは作らない。メモリを圧縮して使う zram を設定で有効にしている。

## 5. 設定を GitHub から取ってインストールする

1. git が使えるシェルに入る。

   ```sh
   nix-shell -p git
   ```

2. このリポジトリを `/mnt/etc/nixos` に置く。

   ```sh
   mkdir -p /mnt/etc
   git clone https://github.com/ducky789/devbox-nixos /mnt/etc/nixos
   ```

3. このマシン用の `hardware-configuration.nix` を作る。`--no-filesystems` を付けるのは、マウント先を `configuration.nix` がラベルで決めているから。`configuration.nix` はすでにあるので上書きされない。

   ```sh
   nixos-generate-config --root /mnt --no-filesystems
   ```

4. 生成したファイルを git に登録する。flake は git が知っているファイルしか読まないので、これを忘れるとインストールが失敗する（コミットは不要）。

   ```sh
   git -C /mnt/etc/nixos add hardware-configuration.nix
   ```

5. インストールする。数分から数十分かかる。最後に root のパスワードを2回聞かれる。

   ```sh
   nixos-install --flake /mnt/etc/nixos#devbox
   ```

6. ユーザー `sam` のパスワードを決める（コンソールでログインするのに使う。`sudo` にパスワードは要らない）。

   ```sh
   nixos-enter --root /mnt -c 'passwd sam'
   ```

7. 再起動し、画面が消えたらインストール用 USB メモリを抜く。

   ```sh
   exit      # nix-shell を抜ける
   reboot
   ```

## 6. 初めてのログインとリポジトリの用意

1. ユーザー `sam` と手順 5-6 のパスワードでログインする。日本語配列のキーボードなら、記号の位置が US 配列のままになる（「キーボード配列」を参照）。
2. 手順 2 の USB メモリを挿してマウントする。`lsblk` でデバイス名（例：`/dev/sdb1`、番号付きのほう）を確かめる。

   ```sh
   lsblk
   sudo mount /dev/sdb1 /mnt
   ```

3. リポジトリを `~/project` に取り出す。Remote Control はこのフォルダで動く。

   ```sh
   git clone /mnt/project.bundle ~/project
   git -C ~/project remote remove origin
   ```

4. Claude Code のログイン情報を置く。

   ```sh
   install -m 600 /mnt/claude-credentials.json ~/.claude/.credentials.json
   ```

5. USB メモリを外す。

   ```sh
   sudo umount /mnt
   ```

## 7. Claude Code と Remote Control を始める

1. `~/project` で一度だけ Claude Code を手動で起動し、最初の質問に答える。

   ```sh
   cd ~/project
   claude
   ```

   - 「Do you trust the files in this folder?」→ Yes
   - 権限確認をしないモード（bypass permissions）の警告が出たら → 承認する
   - ログインを求められたら、手順 6-4 がうまくいっていない。`/login` を選ぶと URL が出るので、それを別の端末のブラウザで開き、表示されたコードを打ち込む。

   普通に応答が返ってきたら `/exit` で終える。

2. Remote Control のサービスを起動し直す（起動時から動いているが、ここまではフォルダもログインもなく失敗していた）。

   ```sh
   systemctl --user restart claude-remote-control
   systemctl --user status claude-remote-control
   ```

   `active (running)` になっていれば OK。

3. スマホの Claude アプリか、PC のブラウザで claude.ai/code を開く。「devbox」というセッション（緑の点付きのパソコンのアイコン）があれば、そこから操作できる。

4. 今まで使っていた PC で Claude Code のログインが切れたら、そちらで `/login` し直す。

以降、このマシンは電源を入れておくだけでよい。再起動しても、ログインしなくても Remote Control は自動で起動する。止まっても30秒後に自動で起動し直す。

## 8. デザイン用 PC の Penpot を MCP でつなぐ

デザインは同じ LAN の別の PC（デザイン用 PC）で動く Penpot で行い、このマシンの Claude Code が Penpot の MCP サーバーからそれを読む。Penpot はこのマシンでは動かさないので、ビルドとメモリを取り合わない。

前提：デザイン用 PC で、Penpot（MCP 込みの公式 Docker 構成）がポート 9001 で動いていて、LAN からそのポートに届くこと。両方のマシンで mDNS（avahi）が有効なこと（このマシンは `configuration.nix` で有効）。以下、デザイン用 PC の名前を `design-pc` とする（実際のホスト名に置き換える）。

1. デザイン用 PC のブラウザで `http://localhost:9001` を開き、アカウントを作ってログインする。
2. Penpot の「Your account → Integrations → MCP Server」で MCP を有効にし、MCP キーを作る。キーは一度しか表示されない。同じ画面で、キーが `userToken` として入ったサーバーの URL をコピーする。
3. このマシンからデザイン用 PC に届くか確かめる。IP アドレスが表示されれば OK。

   ```sh
   getent hosts design-pc.local
   ```

4. Claude Code に MCP サーバーを登録する。手順 2 の URL の `localhost` を `design-pc.local` に置き換えたものを使う。キーは `~/.claude.json` に保存される。

   ```sh
   claude mcp add --scope user --transport http penpot "http://design-pc.local:9001/mcp/stream?userToken=キー"
   systemctl --user restart claude-remote-control
   ```

5. 使うとき：デザイン用 PC の Penpot で対象のファイルを開き、ツールバーの「MCP → Connect」でそのタブをつなぐ。**タブを閉じたり休止させたりすると MCP は使えない**（Chrome なら「常にアクティブにするサイト」に追加しておく）。

MCP が使えるのは、デザイン用 PC の電源が入っていて、Penpot のタブがつながっている間だけ。実装に必要なデザインは、つながっている間に Claude に Markdown と PNG でリポジトリへ書き出させておく。

## 普段の操作

マシンの前で `sam` としてログインして使う。

| やりたいこと | コマンド |
|---|---|
| Remote Control の状態 | `systemctl --user status claude-remote-control` |
| Remote Control の出力（URL、エラー） | `journalctl --user -u claude-remote-control -f`（`Ctrl-C` で終了） |
| Remote Control を止める | `systemctl --user stop claude-remote-control` |
| Remote Control を起動し直す | `systemctl --user restart claude-remote-control` |
| 電源を切る | `sudo poweroff` |

`ANTHROPIC_API_KEY` は設定しないこと。Remote Control は claude.ai のログインでしか動かない。

## 設定を変える

設定は `/etc/nixos` にある（GitHub からの clone）。

```sh
cd /etc/nixos
sudo hx configuration.nix                               # 編集する
sudo nixos-rebuild switch --flake /etc/nixos#devbox     # 反映する
```

- GitHub 側の変更を取り込む：`sudo git -C /etc/nixos pull` のあと `nixos-rebuild switch`。
- パッケージを新しくする（Claude Code も含む）：`sudo nix flake update --flake /etc/nixos` のあと `nixos-rebuild switch`。
- 反映後に起動しなくなったら：起動メニューで1つ前の世代を選ぶ。
- `claude/settings.json` などはリンクで読み取り専用なので、Claude Code の `/config` で変えた設定は保存されない。`/etc/nixos/claude/` を編集して `nixos-rebuild switch` する。

## キーボード配列

日本語配列なら、`configuration.nix` に次の1行を足して `nixos-rebuild switch` する。

```nix
console.keyMap = "jp106";
```

## ハードウェア

- NVIDIA の GPU：`services.xserver.videoDrivers = [ "nvidia" ];` と `hardware.nvidia.open = true;` を足す。Intel と AMD は追加の設定は要らない。
- メモリ：LLVM などの大きなビルドはメモリを多く使う。32 GiB 以上がよい。
