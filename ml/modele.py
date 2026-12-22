"""Éléments partagés par le notebook d'analyse et le script d'écriture des scores."""

import os
from getpass import getpass
from pathlib import Path

import pandas as pd
from sklearn.compose import ColumnTransformer
from sklearn.ensemble import RandomForestClassifier
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import OneHotEncoder
from sklearn.tree import DecisionTreeClassifier
from sqlalchemy import URL, create_engine, text

REQUETE = Path(__file__).with_name("apprentissage.sql")

NUMERIQUES = [
    "delai_livraison_jours",
    "retard_jours",
    "prix_total",
    "frais_port",
    "nb_articles",
    "nb_vendeurs",
    "meme_etat",
    "nb_echeances",
]
CATEGORIELLES = ["categorie", "mode_paiement"]
VARIABLES = NUMERIQUES + CATEGORIELLES

# Commandes passées avant cette date : apprentissage. À partir de cette date : test.
DATE_COUPURE = pd.Timestamp("2018-05-01")
GRAINE = 42


def connexion():
    """Ouvre la connexion à l'entrepôt.

    Les variables PGHOST, PGPORT, PGUSER, PGDATABASE et PGPASSWORD sont utilisées
    si elles existent. Sinon, le mot de passe est demandé et n'est jamais enregistré.
    """
    return create_engine(
        URL.create(
            "postgresql+psycopg2",
            username=os.getenv("PGUSER", "postgres"),
            password=os.getenv("PGPASSWORD") or getpass("Mot de passe PostgreSQL : "),
            host=os.getenv("PGHOST", "localhost"),
            port=int(os.getenv("PGPORT", "5432")),
            database=os.getenv("PGDATABASE", "olist"),
        )
    )


def charger_commandes(moteur):
    """Retourne une ligne par commande livrée."""
    with moteur.connect() as cx:
        return pd.read_sql(
            text(REQUETE.read_text(encoding="utf-8")), cx, parse_dates=["date_achat"]
        )


def decouper(commandes):
    """Sépare les clients encore contactables en apprentissage (anciens) et test (récents).

    Les commandes sans avis n'ont pas de cible. Celles notées avant l'arrivée du colis sont
    écartées : à la livraison, leur avis ne peut plus être évité.
    """
    notees = commandes.dropna(subset=["mecontent"]).astype({"mecontent": int})
    contactables = notees[~notees["deja_note"]]
    ancien = contactables["date_achat"] < DATE_COUPURE
    return contactables[ancien], contactables[~ancien]


def _pipeline(classifieur):
    preparation = ColumnTransformer(
        [
            ("num", "passthrough", NUMERIQUES),
            (
                "cat",
                OneHotEncoder(
                    handle_unknown="infrequent_if_exist",
                    min_frequency=200,
                    sparse_output=False,
                ),
                CATEGORIELLES,
            ),
        ],
        verbose_feature_names_out=False,
    )
    return Pipeline([("preparation", preparation), ("modele", classifieur)])


def creer_arbre(max_depth=5, min_samples_leaf=200):
    return _pipeline(
        DecisionTreeClassifier(
            max_depth=max_depth,
            min_samples_leaf=min_samples_leaf,
            class_weight="balanced",
            random_state=GRAINE,
        )
    )


def creer_foret(max_depth=14, min_samples_leaf=20):
    return _pipeline(
        RandomForestClassifier(
            n_estimators=300,
            max_depth=max_depth,
            min_samples_leaf=min_samples_leaf,
            class_weight="balanced_subsample",
            n_jobs=4,
            random_state=GRAINE,
        )
    )
