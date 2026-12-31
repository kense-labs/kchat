// Separate OS processes. scripts/test_lan.py provisions the disposable gateway.
import tests.application.lan;

fn main() { lan::run(); }
