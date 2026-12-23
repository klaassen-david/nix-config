# Three filesystems on two disks, as on hephaestus, so filling one takes down
# neither the others nor sshd. Both by-id paths were read from the installer on
# 2026-11-26; nixos-anywhere wipes exactly these. nofail keeps a dead data
# filesystem from stopping boot. Both data filesystems are written by dk only,
# so no root reserve. Layout [USER 2026-11-26].
{ ... }:

{
  disko.devices.disk = {
    # SATA SSD (238 GiB): ESP, root with /nix, the rest for worktrees and repos
    system = {
      type = "disk";
      device = "/dev/disk/by-id/ata-MTFDDAK256TBN-1AR1ZABHA_UGXVK01J7BAA6H";
      content = {
        type = "gpt";
        partitions = {
          ESP = {
            size = "1G";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = [ "umask=0077" ];
            };
          };
          root = {
            size = "80G";
            content = {
              type = "filesystem";
              format = "ext4";
              mountpoint = "/";
              mountOptions = [ "noatime" ];
            };
          };
          dev = {
            size = "100%";
            content = {
              type = "filesystem";
              format = "ext4";
              mountpoint = "/mnt/dev";
              mountOptions = [
                "noatime"
                "nofail"
              ];
              extraArgs = [
                "-L"
                "vulc-dev"
                "-m"
                "0"
              ];
            };
          };
        };
      };
    };

    # NVMe (477 GiB), whole disk: compile output and measurement data, the
    # heaviest writer, kept off the /nix disk
    work = {
      type = "disk";
      device = "/dev/disk/by-id/nvme-SAMSUNG_MZVL2512HCJQ-00BL7_S64KNX1TB09834";
      content = {
        type = "gpt";
        partitions.scratch = {
          size = "100%";
          content = {
            type = "filesystem";
            format = "ext4";
            mountpoint = "/mnt/scratch";
            mountOptions = [
              "noatime"
              "nofail"
            ];
            extraArgs = [
              "-L"
              "vulc-scratch"
              "-m"
              "0"
            ];
          };
        };
      };
    };
  };
}
