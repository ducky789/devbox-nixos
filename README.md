# devbox

Claude Code 専用の、画面なし（CLI のみ）の NixOS マシンの設定です。今使っている PC から SSH で入って操作します。

| ファイル | 内容 |
|---|---|
| `flake.nix` | 入力（nixpkgs 26.05、claude-code-nix）とマシン `devbox` の定義 |
| `flake.lock` | 入力のバージョンの固定 |
| `configuration.nix` | システムの設定すべて |
| `authorized_key.pub` | SSH で入れる鍵（今使っている PC の公開鍵） |
| `claude/` | `~/.claude` にリンクされる Claude Code の設定（`settings.json`、`CLAUDE.md`） |
| `zellij/` | `~/.config/zellij` にリンクされる zellij の設定 |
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

## 2. USB メモリから起動する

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

## 3. ディスクを分ける（パーティション）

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

## 4. 設定を GitHub から取ってインストールする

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

## 5. SSH で入れるようにする

1. 開発機のコンソールで `sam` としてログインし、IP アドレスを確かめる（`inet 192.168.x.x` の部分）。ルーターの設定で、この IP アドレスを開発機に固定しておくとよい（DHCP の予約）。

   ```sh
   ip -4 addr show
   ```

2. 今使っている PC の `~/.ssh/config` に次を足す（`192.168.x.x` を確かめた IP アドレスに置き換える）。以降は `ssh devbox` で入れる。

   ```
   Host devbox
     HostName 192.168.x.x
     User sam
   ```

3. 接続する。初回は鍵の確認を聞かれるので `yes` と答える。パスワードは聞かれない（`authorized_key.pub` の鍵で入る）。

   ```sh
   ssh devbox
   ```

## 6. リポジトリを送る（今使っている PC で）

開発機に空のリポジトリ `~/project` を作り、今使っている PC から SSH で `git push` する。`updateInstead` は、push されたときに開発機側の作業ツリーも更新する設定。

```sh
ssh devbox 'git init -q ~/project && git -C ~/project config receive.denyCurrentBranch updateInstead'
cd ~/開発するリポジトリのフォルダ                  # 実際の場所に置き換える
git remote add devbox devbox:project
git push devbox main
```

`target/` などコミットしていないものは送られない。開発機で必要になれば、Claude がビルドし直す。

## 7. Claude Code にログインする

1. 開発機に入り、zellij のセッション `claude` の中で Claude Code を起動する（zellij については「普段の操作」を参照）。

   ```sh
   ssh -t devbox 'cd ~/project && zellij attach -c claude'
   claude
   ```

2. 最初の質問に答える。
   - 「Do you trust the files in this folder?」→ Yes
   - 権限確認をしないモード（bypass permissions）の警告が出たら → 承認する
3. ログインを求められたら「Claude account with subscription」を選ぶ。URL が表示されるので、ターミナル上で選択してコピーし、今使っている PC のブラウザで開く。ログイン後に表示されるコードを、ターミナルの `Paste code here` に貼り付ける。

## 普段の操作

今使っている PC から：

| やりたいこと | コマンド |
|---|---|
| 開発機の zellij に入る（なければ作る） | `ssh -t devbox 'cd ~/project && zellij attach -c claude'` |
| zellij から抜ける（claude は動き続ける） | `Ctrl-g` → `Ctrl-o` → `d` |
| 開発機での作業（コミット）を取り込む | `git pull devbox main` |
| こちらの変更を開発機へ送る | `git push devbox main` |
| 開発機の電源を切る | `ssh devbox sudo poweroff` |

- Claude Code は zellij の中で動かす。SSH が切れても止まらず、同じコマンドで入り直すと元の画面に戻る。zellij の外で動かした claude は、SSH が切れると終了する。
- zellij は全部のキーを Claude Code に渡す「locked」モードで始まる。zellij を操作するときだけ `Ctrl-g` で解除する（画面下に操作の一覧が出る）。もう一度 `Ctrl-g` で locked に戻る。
- 同じファイルを両方で同時に変えないこと。取り込みと送信で衝突する。
- 開発機側に未コミットの変更があると、`git push devbox main` は失敗する。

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
