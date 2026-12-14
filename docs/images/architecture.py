# 아키텍처 그림 생성 스크립트
#   pip install diagrams  (Graphviz 필요)
#   python architecture.py  → architecture.png
import os
from pathlib import Path

import diagrams

from diagrams import Cluster, Diagram, Edge
from diagrams.onprem.client import Client, Users
from diagrams.onprem.container import Docker
from diagrams.onprem.database import PostgreSQL
from diagrams.onprem.network import Nginx
from diagrams.programming.framework import Spring

# 라이브러리에 들어 있는 Docker 로고를 묶음 제목에 쓴다
DOCKER_ICON = os.path.join(Path(diagrams.__file__).parent.parent, Docker._icon_dir, Docker._icon)

def icon_label(icon, text):
    return (
        '<<TABLE BORDER="0" CELLSPACING="4"><TR>'
        f'<TD FIXEDSIZE="TRUE" WIDTH="28" HEIGHT="28"><IMG SCALE="TRUE" SRC="{icon}"/></TD>'
        f'<TD><B>{text}</B></TD>'
        '</TR></TABLE>>'
    )

graph_attr = {"bgcolor": "white", "pad": "0.4", "dpi": "144", "fontsize": "13", "splines": "spline", "nodesep": "0.7", "ranksep": "1.1"}
node_attr = {"fontsize": "12"}
edge_attr = {"fontsize": "11", "color": "#5b636b", "fontcolor": "#3a4047"}

with Diagram("", filename="architecture", outformat="png", show=False, direction="LR",
             graph_attr=graph_attr, node_attr=node_attr, edge_attr=edge_attr):
    game = Client("Convergent Chrono\n(Unity client)")
    admin = Users("Team\n(browser)")

    with Cluster("Oracle Cloud · ARM VM (Ubuntu)",
                 graph_attr={"bgcolor": "#f4f5f7", "pencolor": "#c9ced4", "fontsize": "13", "style": "rounded"}):
        with Cluster(icon_label(DOCKER_ICON, "Docker Compose"),
                     graph_attr={"bgcolor": "#e8f3fd", "pencolor": "#2496ed", "style": "rounded,dashed"}):
            web = Nginx("chronos-web :80\nadmin dashboard\n(Vanilla JS · Chart.js)")
            server = Spring("chronos-server :8080\nSpring Boot · JdbcTemplate")
            db = PostgreSQL("chronos-postgres :5432\nPostgreSQL 16")

    game >> Edge(label="POST /api/v1/logs") >> server
    admin >> Edge(label="GET /  (HTML · JS)") >> web
    admin >> Edge(label="GET /api/admin/*", style="dashed") >> server
    server >> Edge(label="JDBC (internal network)") >> db
