import os

bind = f"{os.getenv('BIND_HOST', '0.0.0.0')}:{int(os.getenv('PORT', '8080'))}"
workers = 2
threads = 2
accesslog = "-"
