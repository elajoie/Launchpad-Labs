# Sourced by the job scripts. Uses bash built-ins only: the slurmd image is minimal
# and has no hostname, ip or awk command.
# pod_ip: this pod's IP address, from the /etc/hosts entry Kubernetes writes for it.
pod_ip() {
  local ip name
  while read -r ip name _; do
    case "$name" in "$HOSTNAME"|"$HOSTNAME".*) echo "$ip"; return 0 ;; esac
  done < /etc/hosts
  return 1
}
