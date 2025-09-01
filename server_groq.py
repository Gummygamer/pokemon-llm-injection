import os
from flask import Flask, request, jsonify
from groq import Groq

# 1) pip install flask groq
# 2) export GROQ_API_KEY=...  (from https://console.groq.com)
# 3) python3 server_groq.py

app = Flask(__name__)

# Model selection: override with GROQ_MODEL if you like.
# Good choices on Groq:
#   - "deepseek-r1-distill-llama-70b"  (concise reasoning, very fast on Groq)
#   - "llama-3.3-70b-versatile"        (balanced general assistant)
#   - "llama-3.1-8b-instant"           (tiny & cheap, still fine for short lines)
MODEL = os.getenv("GROQ_MODEL", "meta-llama/llama-4-scout-17b-16e-instruct")

client = Groq(api_key=os.getenv("GROQ_API_KEY"))

SYSTEM = (
    "You are an NPC in an 8-bit Game Boy RPG (Pokémon Gen I). "
    "Constraints: <= 32 VISIBLE CHARACTERS total, "
    "diegetic, family-friendly, no emojis, no quotes. "
    "Avoid line breaks; one short sentence only."
)

def call_groq(prompt: str) -> str:
    # Chat Completions per Groq API
    # https://console.groq.com/docs/api-reference
    resp = client.chat.completions.create(
        model=MODEL,
        messages=[
            {"role": "system", "content": SYSTEM},
            {"role": "user", "content": prompt},
        ],
        max_tokens=40,          # keep it short
        temperature=0.7,
    )
    text = resp.choices[0].message.content.strip()
    # Hard safety rails for Gen I font & box size:
    text = text.replace("\n", " ").upper()
    if len(text) > 32:
        text = text[:32]
    # Basic glyph whitelist (A–Z 0–9 space .,!?:;)
    allowed = set("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 .,!?:;()[]")
    text = "".join(ch if ch in allowed else " " for ch in text)
    return text or "HELLO THERE, TRAINER."

@app.post("/gb_dialog")
def gb_dialog():
    data = request.get_json(force=True) or {}
    user_prompt = data.get("prompt", "POKEMON RB NPC: SPEAK IN-UNIVERSE, <=32 CHARS.")
    line = call_groq(user_prompt)
    return jsonify({"text": line})

if __name__ == "__main__":
    # Run on localhost to match your mGBA Lua script
    app.run(host="127.0.0.1", port=5057)