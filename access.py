#!/usr/bin/env python3
"""Gerencia somente a regra RDP do WS01 no NSG deste laboratório."""
from __future__ import annotations

import argparse
import ipaddress
import json
import subprocess
import sys


RULE = "Allow-RDP-Student"


def az(*args: str, allow_missing: bool = False):
    result = subprocess.run(["az", *args, "-o", "json"], text=True, capture_output=True)
    if result.returncode:
        if allow_missing and ("ResourceNotFound" in result.stderr or "NotFound" in result.stderr):
            return None
        raise RuntimeError(result.stderr.strip() or f"az {' '.join(args)} falhou")
    return json.loads(result.stdout) if result.stdout.strip() else None


def public_ipv4(value: str) -> str:
    ip = ipaddress.ip_address(value.strip().removesuffix("/32"))
    if ip.version != 4 or not ip.is_global:
        raise ValueError("Informe um IPv4 público individual; faixas e 0.0.0.0/0 são recusadas")
    return f"{ip}/32"


def detected_ip() -> str:
    result = subprocess.run(["curl", "-4fsS", "--max-time", "10", "https://ifconfig.me/ip"],
                            text=True, capture_output=True, check=True)
    return public_ipv4(result.stdout)


def existing_rule(rg: str, nsg: str):
    rules = az("network", "nsg", "rule", "list", "-g", rg, "--nsg-name", nsg)
    return next((rule for rule in rules if rule.get("name") == RULE), None)


def current_ips(rule: dict | None) -> list[str]:
    if not rule:
        return []
    sources = list(rule.get("sourceAddressPrefixes") or [])
    if rule.get("sourceAddressPrefix"):
        sources.append(rule["sourceAddressPrefix"])
    return sorted({public_ipv4(value) for value in sources})


def verify_rule(rule: dict | None, member_ip: str) -> None:
    if not rule:
        return
    destinations = list(rule.get("destinationAddressPrefixes") or [])
    if rule.get("destinationAddressPrefix"):
        destinations.append(rule["destinationAddressPrefix"])
    ports = list(rule.get("destinationPortRanges") or [])
    if rule.get("destinationPortRange"):
        ports.append(rule["destinationPortRange"])
    expected = (
        rule.get("priority") == 100
        and rule.get("direction") == "Inbound"
        and rule.get("access") == "Allow"
        and rule.get("protocol") in ("Tcp", "TCP")
        and ports == ["3389"]
        and destinations == [member_ip]
    )
    if not expected:
        raise RuntimeError("A regra RDP foi alterada fora do script; revise o NSG antes de continuar")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("operation", choices=("add", "remove", "list"))
    parser.add_argument("ip", nargs="?", help="IPv4 público; sem argumento em add, detecta via ifconfig.me")
    parser.add_argument("--rg", required=True)
    parser.add_argument("--nsg", required=True)
    parser.add_argument("--member-ip", required=True)
    args = parser.parse_args()
    rule = existing_rule(args.rg, args.nsg)
    verify_rule(rule, args.member_ip)
    ips = current_ips(rule)
    if args.operation == "list":
        print("IPs liberados para RDP:", ", ".join(ips) if ips else "nenhum")
        return 0
    if args.ip:
        chosen = public_ipv4(args.ip)
    else:
        try:
            chosen = detected_ip()
        except (subprocess.CalledProcessError, ValueError) as exc:
            parser.error(f"Não foi possível detectar seu IPv4 externo: {exc}. Passe o IP explicitamente.")
        if args.operation == "add":
            answer = input(f"O IP externo detectado é {chosen}. Liberar este IP para RDP? [s/N] ").strip().casefold()
            if answer not in ("s", "sim"):
                print("Nenhuma regra alterada. Use 'access add IP' para informar outro endereço.")
                return 0
    if args.operation == "add":
        if chosen in ips:
            print(f"{chosen} já está liberado")
            return 0
        ips.append(chosen)
        ips.sort()
        if rule:
            az("network", "nsg", "rule", "update", "-g", args.rg, "--nsg-name", args.nsg,
               "-n", RULE, "--source-address-prefixes", *ips)
        else:
            az("network", "nsg", "rule", "create", "-g", args.rg, "--nsg-name", args.nsg,
               "-n", RULE, "--priority", "100", "--direction", "Inbound", "--access", "Allow",
               "--protocol", "Tcp", "--source-port-ranges", "*", "--destination-port-ranges", "3389",
               "--source-address-prefixes", *ips, "--destination-address-prefixes", args.member_ip)
    else:
        if chosen not in ips:
            print(f"{chosen} não estava liberado")
            return 0
        ips.remove(chosen)
        if ips:
            az("network", "nsg", "rule", "update", "-g", args.rg, "--nsg-name", args.nsg,
               "-n", RULE, "--source-address-prefixes", *ips)
        else:
            az("network", "nsg", "rule", "delete", "-g", args.rg, "--nsg-name", args.nsg, "-n", RULE)
    print("IPs liberados para RDP:", ", ".join(ips) if ips else "nenhum")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (RuntimeError, ValueError) as exc:
        print(f"Erro: {exc}", file=sys.stderr)
        sys.exit(1)
