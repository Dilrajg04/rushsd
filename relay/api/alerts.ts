import { relay } from "../lib/relay";

export function GET(request: Request): Promise<Response> {
  return relay(request, "alerts", process.env);
}
