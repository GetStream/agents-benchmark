import { eveChannel } from "eve/channels/eve";
import { none } from "eve/channels/auth";

// Open, like the other two agents in this benchmark: the VM's firewall admits only the
// benchmark clients.
export default eveChannel({
  auth: [none()],
});
