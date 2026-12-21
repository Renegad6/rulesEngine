from __future__ import annotations

import json
import subprocess
import sys
import threading
from pathlib import Path
from typing import Any, Dict, List, Sequence


class PrologEngineError(RuntimeError):
    """Raised when the Prolog game engine rejects a command."""


class GameEngine:
    """Python client for a persistent SWI-Prolog game-engine process."""

    def __init__(self, swipl: str = "swipl") -> None:
        repository_root = Path(__file__).resolve().parents[1]
        bridge = repository_root / "python_bridge.pl"
        self._process = subprocess.Popen(
            [swipl, "-q", "-s", str(bridge)],
            cwd=repository_root,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=sys.stderr,
            text=True,
            encoding="utf-8",
            bufsize=1,
        )
        self._next_request_id = 1
        self._lock = threading.Lock()
        self._closed = False

    def create_tic_tac_toe(
        self, game_id: str, players: Sequence[str]
    ) -> Dict[str, Any]:
        return self._request(
            "create_tic_tac_toe",
            {"game_id": game_id, "players": list(players)},
        )

    def available_games(self) -> List[str]:
        return self._request("available_games", {})

    def game_info(self, game_id: str) -> Dict[str, Any]:
        return self._request("game_info", {"game_id": game_id})

    def replay_game(
        self, game_id: str, instance_id: str, moves: Sequence[int]
    ) -> Dict[str, Any]:
        return self._request(
            "replay_game",
            {
                "game_id": game_id,
                "instance_id": instance_id,
                "moves": list(moves),
            },
        )

    def replay_game_for_player(
        self,
        game_id: str,
        instance_id: str,
        moves: Sequence[int],
        viewer: str,
    ) -> Dict[str, Any]:
        return self._request(
            "replay_game_for_player",
            {
                "game_id": game_id,
                "instance_id": instance_id,
                "moves": list(moves),
                "viewer": viewer,
            },
        )

    def available_actions(self, game_id: str) -> List[Dict[str, Any]]:
        return self._request("available_actions", {"game_id": game_id})

    def play(self, game_id: str, cell: int) -> Dict[str, Any]:
        return self._request("play", {"game_id": game_id, "cell": cell})

    def current_player(self, game_id: str) -> str:
        return self._request("current_player", {"game_id": game_id})

    def board(self, game_id: str) -> List[Dict[str, Any]]:
        return self._request("board", {"game_id": game_id})

    def game_status(self, game_id: str) -> str:
        return self._request("game_status", {"game_id": game_id})

    def game_result(self, game_id: str) -> Dict[str, Any]:
        return self._request("game_result", {"game_id": game_id})

    def reset(self) -> None:
        self._request("reset", {})

    def close(self) -> None:
        if self._closed:
            return
        self._closed = True
        if self._process.stdin is not None:
            self._process.stdin.close()
        try:
            try:
                self._process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                self._process.terminate()
                self._process.wait(timeout=5)
        finally:
            if self._process.stdout is not None:
                self._process.stdout.close()

    def __enter__(self) -> GameEngine:
        return self

    def __exit__(self, exc_type: Any, exc_value: Any, traceback: Any) -> None:
        self.close()

    def _request(self, command: str, args: Dict[str, Any]) -> Any:
        with self._lock:
            if self._closed:
                raise RuntimeError("GameEngine is closed")
            if self._process.poll() is not None:
                raise RuntimeError(
                    f"Prolog engine exited with code {self._process.returncode}"
                )
            if self._process.stdin is None or self._process.stdout is None:
                raise RuntimeError("Prolog engine pipes are unavailable")

            request_id = self._next_request_id
            self._next_request_id += 1
            request = {
                "id": request_id,
                "command": command,
                "args": args,
            }
            try:
                self._process.stdin.write(json.dumps(request) + "\n")
                self._process.stdin.flush()
            except OSError as exc:
                raise RuntimeError("Could not write to the Prolog engine") from exc

            response_line = self._process.stdout.readline()
            if not response_line:
                raise RuntimeError(
                    f"Prolog engine closed its output "
                    f"(exit code {self._process.poll()})"
                )
            try:
                response = json.loads(response_line)
            except json.JSONDecodeError as exc:
                raise RuntimeError(
                    f"Invalid response from Prolog engine: {response_line.rstrip()}"
                ) from exc
            if response.get("id") != request_id:
                raise RuntimeError(
                    f"Unexpected response id: {response.get('id')!r}"
                )
            if "error" in response:
                raise PrologEngineError(response["error"])
            if "result" not in response:
                raise RuntimeError("Prolog response has no result")
            return response["result"]
