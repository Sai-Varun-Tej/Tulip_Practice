
import importlib.util
from pathlib import Path


PROJECT_ROOT = Path(__file__).resolve().parents[2]

SCRIPT_PATH = PROJECT_ROOT / "week-2" / "scripts" / "esp_spi_counter.py"
PCAP_PATH = PROJECT_ROOT / "week-2" / "tests" / "fixtures" / "esp_spi_test.pcap"

spec = importlib.util.spec_from_file_location(
    "esp_spi_counter", SCRIPT_PATH
)
counter_module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(counter_module)

count_esp_packets_per_spi = counter_module.count_esp_packets_per_spi


def test_esp_packets_per_spi():
    counts = count_esp_packets_per_spi(str(PCAP_PATH))

    assert counts[0x11111111] == 2
    assert counts[0x22222222] == 3
    assert sum(counts.values()) == 5
    assert len(counts) == 2
