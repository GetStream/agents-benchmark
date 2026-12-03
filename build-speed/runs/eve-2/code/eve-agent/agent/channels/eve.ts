import { eveChannel } from "eve/channels/eve";
import { httpBasic, localDev } from "eve/channels/auth";

// Only the Go backend calls this channel; it shares EVE_BACKEND_SECRET with the agent.
export default eveChannel({
  auth: [
    localDev(),
    httpBasic({
      username: "kitebase-backend",
      get password() {
        return process.env.EVE_BACKEND_SECRET ?? "";
      },
    }),
  ],
});
