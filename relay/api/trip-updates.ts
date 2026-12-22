import { relay } from "../lib/relay";

export function GET(request: Request): Promise<Response> {
  return relay(request, "trip-updates", process.env);
}
