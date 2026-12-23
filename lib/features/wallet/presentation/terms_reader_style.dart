import 'dart:convert';

/// Styles the official document without replacing its text or version date.
String termsReaderStyle({
  required double fontSize,
  required bool reduceMotion,
  bool dark = true,
}) {
  var css =
      '''
:root { color-scheme: dark !important; }
html, body, main { background: #0B0B0B !important; color: #A4A4A4 !important; }
html { scroll-behavior: ${reduceMotion ? 'auto' : 'smooth'}; }
body { margin: 0 !important; font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif !important; font-size: ${fontSize}px !important; line-height: 1.85 !important; -webkit-text-size-adjust: 100%; }
main { box-sizing: border-box; width: 100% !important; max-width: 760px !important; margin: 0 auto !important; padding: 0 24px 48px !important; }
header { position: relative; padding: 24px 0 28px !important; border-bottom: 1px solid #292929 !important; }
header::before { content: ''; display: block; width: 32px; height: 2px; background: #626262; margin-bottom: 24px; }
.eyebrow { color: #929292 !important; font-size: .72em !important; font-weight: 500 !important; line-height: 1.5 !important; letter-spacing: 1.5px !important; margin-bottom: 12px !important; text-transform: uppercase; }
h1 { color: #C4C4C4 !important; font-family: inherit !important; font-size: 1.9em !important; font-weight: 600 !important; line-height: 1.25 !important; letter-spacing: -.5px !important; margin: 0 0 16px !important; overflow-wrap: anywhere; }
.updated { color: #929292 !important; font-size: .8em !important; line-height: 1.6 !important; margin: 0 !important; }
section { margin-top: 32px !important; padding-top: 32px !important; border-top: 1px solid #292929 !important; }
section.intro { margin-top: 0 !important; border-top: 0 !important; }
h2, h3 { color: #B8B8B8 !important; font-size: 1.2em !important; line-height: 1.5 !important; font-weight: 600 !important; margin: 0 0 16px !important; overflow-wrap: anywhere; }
p, li { color: #A4A4A4 !important; overflow-wrap: anywhere; text-align: left !important; }
p { margin: 0 0 20px !important; }
.lead { color: #A4A4A4 !important; font-size: 1em !important; line-height: inherit !important; }
ul, ol { padding: 16px 20px 16px 36px !important; background: #111111 !important; border: 0 !important; border-radius: 12px; }
li { margin: 8px 0 !important; }
li::marker { color: #929292 !important; }
a { color: #B8B8B8 !important; text-decoration: underline !important; text-underline-offset: 4px; overflow-wrap: anywhere; }
a:focus-visible { outline: 1px solid #A4A4A4; outline-offset: 4px; }
.emphasis, .contact { background: #181818 !important; color: #B8B8B8 !important; padding: 20px !important; border: 1px solid #292929 !important; border-radius: 12px; font-size: .95em !important; line-height: 1.8 !important; font-weight: 500 !important; }
strong, b { color: #B8B8B8 !important; }
::selection { background: #3A3A3A; color: #C4C4C4; }
''';
  if (!dark) {
    for (final entry in {
      '#0B0B0B': '#F4F4F4',
      '#A4A4A4': '#525252',
      '#292929': '#E3E3E3',
      '#626262': '#BDBDBD',
      '#929292': '#525252',
      '#C4C4C4': '#000000',
      '#B8B8B8': '#000000',
      '#111111': '#F0F0F0',
      '#181818': '#FFFFFF',
      '#3A3A3A': '#BDBDBD',
    }.entries) {
      css = css.replaceAll(entry.key, entry.value);
    }
    css = css.replaceAll('color-scheme: dark', 'color-scheme: light');
    css += 'a { color: #000000 !important; }';
  }
  return '''
(() => {
  let style = document.getElementById('qwold-terms-reader');
  if (!style) {
    style = document.createElement('style');
    style.id = 'qwold-terms-reader';
    document.head.appendChild(style);
  }
  style.textContent = ${jsonEncode(css)};
  let viewport = document.querySelector('meta[name="viewport"]');
  if (!viewport) {
    viewport = document.createElement('meta');
    viewport.name = 'viewport';
    document.head.appendChild(viewport);
  }
  viewport.content = 'width=device-width, initial-scale=1';
  const scheme = document.querySelector('meta[name="color-scheme"]');
  if (scheme) scheme.content = '${dark ? 'dark' : 'light'}';
})();
''';
}
