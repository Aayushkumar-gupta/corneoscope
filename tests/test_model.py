import pytest
import sklearn.base
from sklearn.exceptions import InconsistentVersionWarning

from corneoscope.classify.labels import LABELS
from corneoscope.classify.model import THRESHOLD_GRID, ClauseModel


def training_data():
    """Each label gets its own made-up word; plain paragraphs get none."""
    texts, labels = [], []
    for number, label in enumerate(LABELS):
        for variant in range(4):
            texts.append(f"the parties agree on topic{number} in case {variant}")
            labels.append(frozenset({label}))
    for variant in range(12):
        texts.append(f"the parties agree that notices go out in case {variant}")
        labels.append(frozenset())
    return texts, labels


def test_learns_each_label():
    texts, labels = training_data()

    model = ClauseModel().fit(texts, labels)

    assert model.predict(["we agree on topic3 here", "notices go out"]) == [
        frozenset({LABELS[3]}),
        frozenset(),
    ]


def test_probabilities_have_one_column_per_label():
    texts, labels = training_data()

    probabilities = ClauseModel().fit(texts, labels).probabilities(["topic1"])

    assert probabilities.shape == (1, len(LABELS))


def test_thresholds_are_tuned_per_label_from_the_grid():
    texts, labels = training_data()
    model = ClauseModel().fit(texts, labels)

    model.tune_thresholds(texts, labels)

    assert all(threshold in THRESHOLD_GRID for threshold in model.thresholds)
    assert model.predict(texts) == labels


def test_saved_model_predicts_the_same(tmp_path):
    texts, labels = training_data()
    model = ClauseModel().fit(texts, labels)
    path = tmp_path / "model.joblib"

    model.save(path)

    assert ClauseModel.load(path).predict(texts) == model.predict(texts)


# pytest turns every warning into an error (pyproject.toml). Outside tests this one
# is only printed, so ignore it here to prove load() refuses the model by itself.
@pytest.mark.filterwarnings("ignore::sklearn.exceptions.InconsistentVersionWarning")
def test_a_model_from_another_scikit_learn_version_is_refused(tmp_path, monkeypatch):
    texts, labels = training_data()
    path = tmp_path / "model.joblib"
    monkeypatch.setattr(sklearn.base, "__version__", "0.0.1")
    ClauseModel().fit(texts, labels).save(path)
    monkeypatch.undo()

    with pytest.raises(InconsistentVersionWarning):
        ClauseModel.load(path)


def test_a_label_in_one_sentence_of_a_long_text_is_found():
    texts, labels = training_data()
    model = ClauseModel().fit(texts, labels)
    filler = " ".join(f"Notices go out in case {n}." for n in range(30))

    assert model.predict([f"{filler} We agree on topic5 here. {filler}"]) == [
        frozenset({LABELS[5]})
    ]


def test_sentence_labels_are_used_when_given():
    texts, labels = training_data()
    sentences = list(zip(texts, labels, strict=True)) + [
        (f"the zebra clause {n}", frozenset({LABELS[0]})) for n in range(4)
    ]

    model = ClauseModel().fit(texts, labels, sentences)

    assert model.sentence.predict_proba(["the zebra clause"])[0, 0] > 0.5


def test_no_texts_give_no_scores():
    texts, labels = training_data()

    assert ClauseModel().fit(texts, labels).probabilities([]).shape == (0, len(LABELS))
