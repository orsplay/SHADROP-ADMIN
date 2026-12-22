Deno.serve(async req => {
  const secret = Deno.env.get("SHADROP_WEBHOOK_SECRET")
  if (req.method !== "POST") return new Response(null, {status:405})
  if (!secret || req.headers.get("X-Telegram-Bot-Api-Secret-Token") !== secret)
    return new Response(null, {status:403})

  const update = await req.json().catch(() => null)
  const msg = update?.message
  if (msg?.chat?.type !== "private" || !Number.isSafeInteger(msg.chat.id) ||
      !/^\/start(?:@shadrop_bot)?(?:\s|$)/i.test(msg.text ?? ""))
    return new Response("OK")

  // Telegram executes this Bot API call as the webhook response.
  return Response.json({
    method: "sendMessage",
    chat_id: msg.chat.id,
    text: "Добро пожаловать в SHADROP!",
    reply_markup: {inline_keyboard: [[{
      text: "Открыть SHADROP",
      web_app: {url: "https://shadrop.com/"}
    }]]}
  })
})
