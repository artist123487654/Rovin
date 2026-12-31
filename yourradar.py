"""Compatibility entry point for existing Rovin installations."""
import sys

from rovin import main


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
