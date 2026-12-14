import 'package:flutter_test/flutter_test.dart';

import 'package:streamix_app/services/cloudstream_index.dart';

void main() {
  test('parses a repo block with a cloudstreamrepo link', () {
    const text = '''
== Official ==
=== CloudStream providers repository ===
{| class="wikitable"
!Shortcodes
!Direct install
|-
|
* cspr
|[cloudstreamrepo://raw.githubusercontent.com/recloudstream/extensions/master/repo.json https://raw.githubusercontent.com/recloudstream/extensions/master/repo.json]
|}
''';
    final repos = CloudstreamIndex.parseWikitext(text);
    final repo = repos.firstWhere((r) => r.url.contains('recloudstream'));
    expect(repo.shortcode, 'cspr');
    expect(repo.name, 'CloudStream providers repository');
    expect(repo.nsfw, isFalse);
  });

  test('marks entries from the 18+ page', () {
    const text = '''
== GizliKeyif ==
{| class="wikitable"
|-
|gizlikeyif
|<span class="external text" rel="mw:ExtLink">[cloudstreamrepo://raw.githubusercontent.com/Kraptor123/Cs-GizliKeyif/refs/heads/master/repo.json https://raw.githubusercontent.com/Kraptor123/Cs-GizliKeyif/refs/heads/master/repo.json]</span>
|}
''';
    final repos = CloudstreamIndex.parseWikitext(text, nsfw: true);
    expect(repos.single.nsfw, isTrue);
    expect(repos.single.url, startsWith('https://'));
  });

  test('resolves a block that only lists a known shortcode', () {
    const text = '''
=== CakesTwix ===
|-
| rowspan="2" |cakes
| rowspan="2" |https://codeberg.org/CakesTwix/cloudstream-extensions-uk/raw/branch/master/repo.json
''';
    final repos = CloudstreamIndex.parseWikitext(text);
    expect(repos.single.shortcode, 'cakes');
    expect(repos.single.url, contains('codeberg.org'));
  });

  test('cleans html and wiki markup from names', () {
    const text = '''
=== Arabic — <span lang="ar" dir="rtl">عربي</span> ===
|[cloudstreamrepo://raw.githubusercontent.com/Abodabodd/re-3arabi/refs/heads/main/repo https://raw.githubusercontent.com/Abodabodd/re-3arabi/refs/heads/main/repo]
''';
    final repos = CloudstreamIndex.parseWikitext(text);
    expect(repos.single.name, 'Arabic — عربي');
  });

  test('skips headings without a repository', () {
    const text = '''
== See also ==
* [[Troubleshooting extensions]]
== Update date ==
The list was last updated on 13 December 2026.
''';
    expect(CloudstreamIndex.parseWikitext(text), isEmpty);
  });
}
