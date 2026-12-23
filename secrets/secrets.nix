let
  priv = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFezQKjTnD8MFIlnHubglFUJ1ePb9pLdzTCoIQoXn3F3 dk@hestia";
  # Host keys of the implementer hosts, generated before the install and handed to
  # nixos-anywhere with --extra-files (also in common/keys/host_<name>.pub).
  hephaestus = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJJABBNmE8ThD0+NbaKAgMwmQqC6k0E9FA3K8qY7noUc root@hephaestus";
  vulcanus = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKPF2CKikhKzJPAwdxpjZdWs69sw5CFUaWq9nmvM0/l4 root@vulcanus";
  files = [
    "ssl-fullchain.age"
    "ssl-key.age"
    "acme-env.age"
    "stalwart-admin-pass.age"
    "stalwart-dk-pass.age"
    "stalwart-nextcloud-pass.age"
    "stalwart-dkim-rsa.age"
    "nextcloud-admin-pass.age"
    "nextcloud-general.age"
    "nextcloud-cmd.age"
    "oauth2-client-secret.age"
    "oauth2-cookie-secret.age"
    "atticd-env.age"
    "attic-token.age"
    "attic-netrc.age"
    "wg-olympus.age"
    "wg-hermes.age"
    "wg-hestia.age"
    "wg-tukl-hermes.age"
    "wg-tukl-hestia.age"
    "smb-dk.age"
    "restic-repo-pass.age"
    "orch-proxy-key.age"
    "wg-fleet-hephaestus.age"
    "wg-fleet-vulcanus.age"
  ];
  # implementer hosts never hold id_priv (decisions/implementer-host.md)
  extraRecipients."wg-fleet-hephaestus.age" = [ hephaestus ];
  extraRecipients."wg-fleet-vulcanus.age" = [ vulcanus ];
in
builtins.listToAttrs (
  map (f: {
    name = f;
    value.publicKeys = [ priv ] ++ (extraRecipients.${f} or [ ]);
  }) files
)
