import { NextResponse } from "next/server";
import { submitWaitlist } from "@/lib/waitlist";

export async function POST(request: Request) {
  let body: unknown;
  try {
    body = await request.json();
  } catch {
    return NextResponse.json({ ok: false, error: "invalid_body" }, { status: 400 });
  }

  const { email, area, role, sport } = (body ?? {}) as Record<string, unknown>;
  if (typeof email !== "string") {
    return NextResponse.json({ ok: false, error: "invalid_email" }, { status: 400 });
  }

  const result = await submitWaitlist({
    email,
    area: typeof area === "string" ? area : undefined,
    role: typeof role === "string" ? role : undefined,
    sport: typeof sport === "string" ? sport : undefined,
  });

  if (!result.ok) {
    const status = result.error === "invalid_email" ? 400 : 502;
    return NextResponse.json(result, { status });
  }
  return NextResponse.json(result);
}
