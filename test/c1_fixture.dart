// Seven real rows of the CDN's C1 words pack (words/c1.<hash>.json, content
// deploy d3f6ed09), trimmed to the fields Wortschatz reads. One is marked
// min_age 18 and two have no frequency rank, so the import rules are tested.
// A Dart file, not JSON, so the on-device fit test can use it too.

/// The pack as the CDN serves it.
const c1Pack = <String, Object?>{
  "schema": 'german-content/words@1',
  "level": 'C1',
  "words": [
    {
      "id": 'de.in-mitleidenschaft-ziehen.a',
      "lemma": 'in Mitleidenschaft ziehen',
      "article": null,
      "gender": null,
      "plural": null,
      "pos": 'other',
      "cefr": 'C1',
      "freq_rank": null,
      "ipa": 'ɪn mˈɪtlˌaɪdənʃˌaft tsˈiːən',
      "translations": {
        "en": ['to affect adversely'],
      },
      "examples": [
        {
          "de": 'Der Sturm zog auch das Dach in Mitleidenschaft.',
          "en": 'The storm also damaged the roof.',
        },
      ],
      "audio": null,
      "icon": {"path": 'icons/c.7409.affect-adversely.webp'},
    },
    {
      "id": 'de.abfangen.v',
      "lemma": 'abfangen',
      "article": null,
      "gender": null,
      "plural": null,
      "pos": 'verb',
      "cefr": 'C1',
      "freq_rank": 7595,
      "ipa": 'ˈapfˌaŋən',
      "translations": {
        "en": ['to intercept', 'to catch'],
      },
      "examples": [
        {
          "de": 'Der Torwart fing den Ball ab.',
          "en": 'The goalkeeper caught the ball.',
        },
      ],
      "audio": null,
      "icon": {"path": 'icons/c.7632.abfangen.webp'},
    },
    {
      "id": 'de.abschiebung.n',
      "lemma": 'Abschiebung',
      "article": 'die',
      "gender": 'f',
      "plural": 'Abschiebungen',
      "pos": 'noun',
      "cefr": 'C1',
      "freq_rank": 34033,
      "ipa": 'ˈapʃˌiːbʊŋ',
      "translations": {
        "en": ['deportation'],
      },
      "examples": [
        {
          "de": 'Die Abschiebung wurde in letzter Minute gestoppt.',
          "en": 'The deportation was stopped at the last minute.',
        },
      ],
      "audio": null,
      "icon": {"path": 'icons/c.6551.deportation.webp'},
      "min_age": 18,
    },
    {
      "id": 'de.abgeordnete.n',
      "lemma": 'Abgeordnete',
      "article": 'der',
      "gender": 'm',
      "plural": 'Abgeordneten',
      "pos": 'noun',
      "cefr": 'C1',
      "freq_rank": null,
      "ipa": 'ˈapɡəˌɔɾdnətə',
      "translations": {
        "en": ['member of parliament'],
      },
      "examples": [
        {
          "de": 'Die Abgeordnete beantwortete Fragen der Bürger.',
          "en": 'The MP answered citizens\' questions.',
        },
      ],
      "audio": null,
      "icon": {"path": 'icons/c.6545.member-of-parliament.webp'},
    },
    {
      "id": 'de.abstoßend.a',
      "lemma": 'abstoßend',
      "article": null,
      "gender": null,
      "plural": null,
      "pos": 'adjective',
      "cefr": 'C1',
      "freq_rank": 8581,
      "ipa": 'ˈapʃtˌoːsənt',
      "translations": {
        "en": ['repulsive'],
      },
      "examples": [
        {
          "de": 'Sein Verhalten finde ich abstoßend.',
          "en": 'I find his behaviour repulsive.',
        },
      ],
      "audio": null,
      "icon": {"path": 'icons/c.7639.repulsive.webp'},
    },
    {
      "id": 'de.allenfalls.a',
      "lemma": 'allenfalls',
      "article": null,
      "gender": null,
      "plural": null,
      "pos": 'adverb',
      "cefr": 'C1',
      "freq_rank": 33724,
      "ipa": 'ˈalənfˌals',
      "translations": {
        "en": ['at most', 'at best'],
      },
      "examples": [
        {
          "de": 'Das dauert allenfalls eine Stunde.',
          "en": 'That will take an hour at most.',
        },
      ],
      "audio": null,
      "icon": null,
    },
    {
      "id": 'de.eindringling.n',
      "lemma": 'Eindringling',
      "article": 'der',
      "gender": 'm',
      "plural": 'Eindringlinge',
      "pos": 'noun',
      "cefr": 'C1',
      "freq_rank": 5013,
      "ipa": 'ˈaɪndɾˌɪŋlɪŋ',
      "translations": {
        "en": ['intruder'],
      },
      "examples": [
        {
          "de": 'Der Hund bellte den Eindringling an.',
          "en": 'The dog barked at the intruder.',
        },
      ],
      "audio": null,
      "icon": {"path": 'icons/c.6658.intruder.webp'},
    },
  ],
};
