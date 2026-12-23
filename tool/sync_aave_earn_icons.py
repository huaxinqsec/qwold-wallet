#!/usr/bin/env python3
"""Bundle verified Aave token icons; run manually when updating the catalog.

Uses Python's standard library and rsvg-convert (librsvg).
The app never runs this tool or contacts GitHub.
Pass --catalog-json for an existing Aave markets GraphQL response.
"""
import argparse
import hashlib
import io
import json
from pathlib import Path
import re
import subprocess
import tempfile
import urllib.request
import zipfile

ROOT = Path(__file__).resolve().parents[1]
WEB3_REV = 'bf3f678dcc662cedea16135f6fcdf6c48bd60a6d'
INTERFACE_REV = '10ee93718548922a87324d9861cb90dcda70415b'
API = 'https://api.v3.aave.com/graphql'


def fetch(url, payload=None):
    request = urllib.request.Request(
        url,
        data=json.dumps(payload).encode() if payload else None,
        headers={'User-Agent': 'AaveEarnIconSync', 'Content-Type': 'application/json'},
    )
    with urllib.request.urlopen(request, timeout=45) as response:
        return response.read()


def graphql(query, variables=None):
    response = json.loads(fetch(API, {'query': query, 'variables': variables or {}}))
    if response.get('errors'):
        raise ValueError(response['errors'])
    return response['data']


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--catalog-json', type=Path)
    parser.add_argument('--web3-zip', type=Path, help='Use an already downloaded source archive')
    args = parser.parse_args()
    if args.catalog_json:
        catalog = json.loads(args.catalog_json.read_text())['data']
    else:
        chains = graphql('query { chains(filter: MAINNET_ONLY) { chainId } }')['chains']
        catalog = graphql('''query($request: MarketsRequest!) {
          markets(request: $request) { chain { chainId } reserves {
            underlyingToken { address symbol name } supplyInfo { apy { value } }
            isPaused isFrozen
          } }
        }''', {'request': {'chainIds': [chain['chainId'] for chain in chains]}})

    archive = zipfile.ZipFile(io.BytesIO(
        args.web3_zip.read_bytes() if args.web3_zip else
        fetch(f'https://codeload.github.com/aave-dao/web3-icons/zip/{WEB3_REV}')
    ))
    prefix = archive.namelist()[0].split('/')[0] + '/'
    names = set(archive.namelist())
    aliases = {}
    for path in sorted(names):
        if path.startswith(prefix + 'src/assets/') and path.endswith('.json'):
            metadata = json.loads(archive.read(path))
            stem = Path(path).stem
            if 'asset' not in metadata.get('type', []):
                continue
            if prefix + f'icons/full/{stem}.svg' not in names:
                continue
            for symbol in [metadata.get('symbol', ''), *metadata.get('aliases', [])]:
                aliases.setdefault(symbol.lower(), stem)

    # Explicit Aave interface token artwork where web3-icons has no exact alias.
    interface_icons = {'CELO': 'celo', 'WBNB': 'wbnb', 'stcUSD': 'stcusd',
                       **{symbol: symbol.lower() for symbol in [
                           'ACRED', 'JAAA', 'JTRSY', 'USCC', 'USTB', 'USYC', 'VBILL', 'mGLOBAL']}}
    output = ROOT / 'assets/earn_tokens'
    output.mkdir(parents=True, exist_ok=True)
    sources = {}
    entries = {}
    missing = {}
    visible = set()
    for market in catalog['markets']:
        chain = market['chain']['chainId']
        for reserve in market['reserves']:
            token = reserve['underlyingToken']
            symbol = token['symbol']
            key = f"{chain}:{token['address'].lower()}"
            if (float(reserve['supplyInfo']['apy']['value']) >= .0001
                    and not reserve.get('isPaused') and not reserve.get('isFrozen')):
                visible.add(key)
            stem = aliases.get(symbol.lower())
            # Reuse the wallet's canonical USDC artwork, including upstream
            # USDC aliases, without downloading another visual variant.
            if stem == 'usdc':
                entries[key] = {'symbol': symbol,
                                'asset': 'assets/native_wallet/usdc_icon.png'}
                continue
            repo = 'aave-dao/web3-icons'
            revision = WEB3_REV
            if not stem:
                stem = interface_icons.get(symbol)
                repo, revision = 'aave/interface', INTERFACE_REV
                if re.fullmatch(r'PT-srUSDe-\d+[A-Z]+\d{4}', symbol, re.I):
                    stem, repo, revision = 'ptsrusde', 'aave-dao/web3-icons', WEB3_REV
                elif re.fullmatch(r'PT-sUSDe-\d+[A-Z]+\d{4}', symbol, re.I):
                    stem, repo, revision = 'ptsusde', 'aave-dao/web3-icons', WEB3_REV
                elif re.fullmatch(r'PT-USDe-\d+[A-Z]+\d{4}', symbol, re.I):
                    stem = 'ptusde'
                elif re.fullmatch(r'PT-USDG-\d+[A-Z]+\d{4}', symbol, re.I):
                    stem = 'ptusdg'
            if not stem:
                missing[key] = symbol
                continue
            relative = f'icons/full/{stem}.svg' if repo == 'aave-dao/web3-icons' else f'public/icons/tokens/{stem}.svg'
            source = f'https://raw.githubusercontent.com/{repo}/{revision}/{relative}'
            filename = ('aave-' if repo == 'aave/interface' else '') + stem + '.png'
            if filename not in sources:
                content = archive.read(prefix + relative) if repo == 'aave-dao/web3-icons' else fetch(source)
                if b'<svg' not in content:
                    raise ValueError(f'Not an SVG: {source}')
                # Rasterize offline to preserve SVG filters/patterns consistently on iOS/Android.
                with tempfile.NamedTemporaryFile(suffix='.svg') as svg:
                    svg.write(content)
                    svg.flush()
                    subprocess.run(['rsvg-convert', '--width', '128', '--height', '128',
                                    '--background-color', 'white',
                                    '--keep-aspect-ratio', '--output', str(output / filename),
                                    svg.name], check=True)
                sources[filename] = {
                    'url': source, 'sourceSha256': hashlib.sha256(content).hexdigest(),
                    'assetSha256': hashlib.sha256((output / filename).read_bytes()).hexdigest(),
                }
            entries[key] = {'symbol': symbol, 'asset': f'assets/earn_tokens/{filename}'}

    # Preserve upstream copyright notices alongside the downloaded artwork.
    (output / 'usdc.png').unlink(missing_ok=True)
    (output / 'WEB3_ICONS_LICENSE.txt').write_bytes(archive.read(prefix + 'LICENSE'))
    (output / 'AAVE_INTERFACE_NOTICE.txt').write_bytes(fetch(
        f'https://raw.githubusercontent.com/aave/interface/{INTERFACE_REV}/LICENSE.md'))
    (output / 'manifest.json').write_text(json.dumps({
        'sources': sources, 'tokens': entries, 'missing': missing,
        'visibleTokens': len(visible), 'visibleMissing': sorted(visible - entries.keys()),
    }, ensure_ascii=False, indent=2) + '\n')
    lines = [
        '// Generated by tool/sync_aave_earn_icons.py; do not edit.',
        '// Exact network + underlying contract mapping; no symbol lookup at runtime.',
        'String? earnTokenIconAsset(int networkId, String address) =>',
        "    _earnTokenIcons['$networkId:${address.trim().toLowerCase()}'];",
        '', 'const _earnTokenIcons = <String, String>{',
    ]
    lines.extend(f"  '{key}': '{value['asset']}'," for key, value in sorted(entries.items()))
    lines.extend(['};', ''])
    (ROOT / 'lib/features/earn/domain/earn_token_icons.dart').write_text('\n'.join(lines))
    print(f'{len(entries)} contracts, {len(sources)} bundled icons; '
          f'visible coverage {len(visible & entries.keys())}/{len(visible)}; '
          f'unmapped: {missing}')
    if visible - entries.keys():
        raise SystemExit('Some currently visible assets have no verified artwork; see manifest.')


if __name__ == '__main__':
    main()
