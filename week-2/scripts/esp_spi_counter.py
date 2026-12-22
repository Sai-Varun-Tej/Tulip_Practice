
from collections import Counter
from scapy.all import rdpcap, ESP


def count_esp_packets_per_spi(pcap_file):
    packets = rdpcap(pcap_file)

    spi_counts = Counter()

    for packet in packets:
        if ESP in packet:
            spi = packet[ESP].spi
            spi_counts[spi] += 1

    return spi_counts


if __name__ == "__main__":
    import sys

    if len(sys.argv) != 2:
        print("Usage: python3 esp_spi_counter.py <pcap_file>")
        sys.exit(1)

    counts = count_esp_packets_per_spi(sys.argv[1])

    print("ESP packets per SPI:\n")

    for spi, count in sorted(counts.items()):
        print(f"SPI: {hex(spi)} | Packets: {count}")

    print("\nUnique SPIs:", len(counts))
    print("Total ESP packets:", sum(counts.values()))
