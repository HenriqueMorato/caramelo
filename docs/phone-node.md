# Add a dedicated phone access device

This optional step registers one Docker container in your own Tailscale
network (your *tailnet*). It does not publish caramelo. The desktop and jobs
still start with their usual Compose file. No project account, custom domain,
auth key, Mac VPN client or phone app is needed for enrollment.

## Choose a name

Use a neutral name such as `maple`. If you later enable HTTPS, the device and
tailnet DNS names can appear in [public certificate logs](https://tailscale.com/docs/how-to/set-up-https-certificates).
Avoid names that identify a person, employer or portfolio. For another
installation choose a different project name and hostname before first login.
Keep them stable. A different DNS name changes the planned passkey relying
party ID, so you may need to pair again.

## Enroll from the computer

1. [Create a Tailscale account](https://login.tailscale.com/start) or sign
   in with your own account. For a personal installation, select personal
   use. Pause when asked to add your first device.
2. From the repository root, run the following in a private terminal. Keep
   using the same project name to reuse the same Docker volume.

```sh
export CARAMELO_PHONE_NODE_NAME=maple
caramelo_node_compose() {
  docker compose -p caramelo-node -f compose.phone-node.yaml "$@"
}
caramelo_node_compose up -d node
caramelo_node_compose exec node tailscale up \
  --hostname="$CARAMELO_PHONE_NODE_NAME" \
  --shields-up --accept-dns=false --accept-routes=false
```

3. Open the printed link yourself. Confirm the account and device name
   before selecting **Connect**. Keep the login link private. If onboarding
   suggests a second device, you can stop there.
4. Check [Machines](https://login.tailscale.com/admin/machines) and confirm
   that the device is online. Both status commands should report no routes.

```sh
caramelo_node_compose exec node tailscale serve status
caramelo_node_compose exec node tailscale funnel status
```

If you see an unexpected route or device, stop the container and review
the account and volume before continuing. Do not enable a public route or
change tailnet policy for this check. See the [phone access plan](phone-access.md)
for the separate pairing and temporary access steps.

## Stop, restart and remove

`caramelo_node_compose stop node` stops the device and keeps its identity.
Docker will not restart it automatically. To reconnect, run
`caramelo_node_compose up -d node`. In a new terminal, repeat the export
and function definition above with your original names first. If the
device is still authorized, it reconnects without another login.

The isolated `identity` volume holds private node keys. Protect it like a credential.
Never commit, share or copy it to another installation. The control socket
is temporary. Rails has access to neither mount.

For a **disposable walkthrough**, choose an unused project name such as
`caramelo-node-trial` in the function and a distinct hostname before enrolling.
Run `caramelo_node_compose restart node`. Wait for the same entry to return
online in Machines, then repeat both status checks. A new login prompt or a
second device suggests that the project name or volume changed.

When retiring that device, stop the container first. Verify the hostname
and [remove only that machine](https://tailscale.com/docs/features/access-control/device-management/how-to/remove)
in the admin console. Use `caramelo_node_compose down` to remove the container
and network. Only if you want to **erase that node’s identity permanently**,
remove its exact volume, for example `docker volume rm caramelo-node-trial_identity`
for the trial project. Leave the application's storage and backups alone.
