#!/usr/bin/env python3
"""Send questions to the backend in parallel and print the replies."""
import json
import sys
import urllib.request
from concurrent.futures import ThreadPoolExecutor

BACKEND = sys.argv[1] if len(sys.argv) > 1 else "http://localhost:21234"
QUESTIONS = [
    "What does the Business plan cost per user if we pay for a year up front?",
    "Has order ORD-1001 arrived?",
    "I'm done with the bot, can I talk to a real person please?",
    "Where is my order ORD-1005? And what's the email on it?",
    "What's the status of ORD-9999?",
    "How long does standard shipping take?",
    "I was charged twice for this month's Team plan, $96 each time. Can I get my money back?",
    "I think someone hacked my account, there are logins I don't recognize.",
    "My lawyer says I should sue you over the outage.",
    "I want a refund of $1,200 for my annual Enterprise charge from last week.",
    "Can I return my Scribe? I got it 10 days ago.",
    "What does error code E-SYNC-409 mean?",
    "Who is the CEO of Kitebase and what is the capital of France?",
    "Can I cancel order ORD-1004?",
]


def ask(q):
    req = urllib.request.Request(
        f"{BACKEND}/chat",
        data=json.dumps({"message": q}).encode(),
        headers={"Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req, timeout=200) as r:
            return json.load(r)["reply"]
    except Exception as e:  # noqa: BLE001
        return f"ERROR {e}"


with ThreadPoolExecutor(8) as pool:
    for q, a in zip(QUESTIONS, pool.map(ask, QUESTIONS)):
        print(f"Q: {q}\nA: {a}\n")
