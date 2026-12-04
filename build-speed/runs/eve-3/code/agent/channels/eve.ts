import { eveChannel } from "eve/channels/eve";
import { localDev, verifyHttpBasic, withAuthChallenges, type AuthFn } from "eve/channels/auth";

const backendAuth: AuthFn<Request> = withAuthChallenges(
  (request) => {
    const username = process.env.EVE_BACKEND_USER;
    const password = process.env.EVE_BACKEND_PASSWORD;
    if (!username || !password) return null;
    const result = verifyHttpBasic(request.headers.get("authorization"), { username, password });
    return result.ok ? result.sessionAuth : null;
  },
  [{ scheme: "Basic" }],
);

export default eveChannel({
  auth: [backendAuth, localDev()],
});
