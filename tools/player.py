# /// script
# requires-python = ">=3.11"
# dependencies = ["websockets>=15,<17"]
# ///
"""Local Polyworld player. Use as a Python client, JSON-lines pipe or MCP server."""

import argparse
import json
import os
import sys
import threading
import time

from websockets.exceptions import ConnectionClosed, InvalidHandshake
from websockets.sync.client import connect


class Player:
    """Serialize requests. On transport loss retry only the exact same envelope."""

    def __init__(self, port: int = 9811):
        self.url = f"ws://127.0.0.1:{port}/player"
        self.token = os.environ["POLYWORLD_AGENT_TOKEN"]
        self.socket = None
        self.lock = threading.Lock()

    def close(self):
        if self.socket is not None:
            self.socket.close()
            self.socket = None

    def request(self, message: dict) -> dict:
        payload = json.dumps(message, separators=(",", ":"), allow_nan=False)
        with self.lock:
            for delay in (0, 0.1, 0.25, 0.5, 1):
                time.sleep(delay)
                try:
                    if self.socket is None:
                        self.socket = connect(
                            self.url,
                            additional_headers={"Authorization": f"Bearer {self.token}"},
                            proxy=None, open_timeout=2, close_timeout=0.2,
                            max_size=8 * 1024 * 1024,
                        )
                    self.socket.send(payload)
                    reply = json.loads(self.socket.recv(timeout=3))
                    if reply.get("error") != "rate_limited":
                        return reply
                except InvalidHandshake:
                    self.close()
                    return {"error": "handshake_failed"}
                except (ConnectionClosed, OSError):
                    self.close()
            return {"error": "disconnected"}

    def describe(self) -> dict:
        return self.request({"op": "describe"})

    def observe(self) -> dict:
        return self.request({"op": "observe"})

    def act(self, observation: dict, order: dict) -> dict:
        return self.request({
            "op": "act", "binding": observation["binding"], "at": observation["at"],
            "id": observation["nextId"], "order": order,
        })


def serve(player: Player):
    from mcp.server.fastmcp import FastMCP

    server = FastMCP("Polyworld")

    @server.tool()
    def describe() -> dict:
        """Get this seat's game, commands and maximum observation age."""
        return player.describe()

    @server.tool()
    def observe() -> dict:
        """Read your player's view. Copy binding, at and nextId into act."""
        return player.observe()

    @server.tool()
    def act(binding: str, at: int, nextId: int, order: dict) -> dict:
        """Queue one order using the latest view. Observe again to check the result."""
        return player.act({"binding": binding, "at": at, "nextId": nextId}, order)

    server.run(transport="stdio")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=int(os.getenv("POLYWORLD_AGENT_PORT", "9811")))
    parser.add_argument("--mcp", action="store_true", help="Use uv run --with mcp")
    args = parser.parse_args()
    player = Player(args.port)
    try:
        if args.mcp:
            serve(player)
        else:
            for line in sys.stdin:
                try:
                    reply = player.request(json.loads(line))
                except ValueError:
                    reply = {"error": "invalid_json"}
                print(json.dumps(reply), flush=True)
    finally:
        player.close()


if __name__ == "__main__":
    main()
