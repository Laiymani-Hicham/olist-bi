"""Écrit les scores de mécontentement dans dw.score_mecontentement.

La forêt aléatoire est entraînée sur les commandes antérieures à DATE_COUPURE, puis
appliquée à toutes les commandes livrées depuis cette date, avec ou sans avis.
La table contient le résultat du dernier calcul : une ligne par commande.

already_reviewed indique les clients qui avaient déjà répondu à l'enquête avant de recevoir
leur colis : un contact à la livraison ne peut plus éviter leur avis.

Utilisation, depuis la racine du dépôt : python ml/ecrire_scores.py
"""

from datetime import datetime

import pandas as pd
from sqlalchemy import text

from modele import DATE_COUPURE, VARIABLES, charger_commandes, connexion, creer_foret, decouper

SEUIL = 0.5


def calculer_scores(commandes):
    train, _ = decouper(commandes)
    foret = creer_foret().fit(train[VARIABLES], train["mecontent"])

    recentes = commandes[commandes["date_achat"] >= DATE_COUPURE]
    probabilite = foret.predict_proba(recentes[VARIABLES])[:, 1]
    return pd.DataFrame(
        {
            "order_id": recentes["order_id"].to_numpy(),
            "probability": probabilite.round(7),
            "predicted_class": (probabilite >= SEUIL).astype(int),
            "calculation_date": datetime.now().replace(microsecond=0),
            "already_reviewed": recentes["deja_note"].to_numpy(dtype=bool),
        }
    )


def ecrire(scores, moteur):
    """Remplace le calcul précédent dans une seule transaction."""
    with moteur.begin() as cx:
        cx.execute(text("DELETE FROM dw.score_mecontentement"))
        scores.to_sql(
            "score_mecontentement",
            cx,
            schema="dw",
            if_exists="append",
            index=False,
            method="multi",
            chunksize=5000,
        )
        en_base = cx.execute(text("SELECT COUNT(*) FROM dw.score_mecontentement")).scalar_one()
        if en_base != len(scores):
            raise RuntimeError(f"{len(scores)} scores calculés, {en_base} écrits : annulation.")


def main():
    moteur = connexion()
    commandes = charger_commandes(moteur)
    scores = calculer_scores(commandes)
    ecrire(scores, moteur)
    print(f"Scores écrits dans dw.score_mecontentement : {len(scores)}")
    a_risque = scores[scores["predicted_class"] == 1]
    print(f"Commandes à risque (score >= {SEUIL}) : {len(a_risque)}")
    print(f"  dont pas encore notées à la livraison : {(~a_risque['already_reviewed']).sum()}")


if __name__ == "__main__":
    main()
