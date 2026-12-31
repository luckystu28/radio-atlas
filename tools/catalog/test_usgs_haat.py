#!/usr/bin/env python3
"""Unit tests for USGS 3DEP terrain HAAT computation on synthetic terrain."""

import math
import unittest

from usgs_haat import compute_haat_from_sampler, parse_tile_nw, tile_name_for


class UsgsHaatTest(unittest.TestCase):
    def test_tile_naming_and_parsing(self):
        self.assertEqual(tile_name_for(39.8805, -76.2684), "n40w077")
        self.assertEqual(parse_tile_nw("n40w077"), (40, -77))
        self.assertEqual(tile_name_for(21.3069, -157.8583), "n22w158")
        self.assertEqual(tile_name_for(61.2181, -149.9003), "n62w150")

    def test_flat_plain_haat_equals_agl(self):
        # Uniform 250 m elevation everywhere -> HAAT == AGL (30 m)
        haat = compute_haat_from_sampler(39.0, -98.0, 30.0, lambda lat, lon: 250.0)
        self.assertIsNotNone(haat)
        self.assertAlmostEqual(haat, 30.0, places=3)

    def test_hilltop_site_gains_prominence(self):
        # Site at 300 m peak; surrounding terrain at 3..16 km is 100 m plain
        site_lat, site_lon = 40.0, -76.5

        def hilltop(lat: float, lon: float) -> float:
            d_deg = math.hypot(lat - site_lat, (lon - site_lon) * math.cos(math.radians(site_lat)))
            return 300.0 if d_deg < 0.01 else 100.0

        haat = compute_haat_from_sampler(site_lat, site_lon, 30.0, hilltop)
        self.assertIsNotNone(haat)
        # (300 + 30) - 100 = 230 m
        self.assertAlmostEqual(haat, 230.0, places=2)

    def test_valley_site_can_produce_negative_haat(self):
        # Site in 100 m valley surrounded by 250 m ridges
        site_lat, site_lon = 40.0, -76.5

        def valley(lat: float, lon: float) -> float:
            d_deg = math.hypot(lat - site_lat, (lon - site_lon) * math.cos(math.radians(site_lat)))
            return 100.0 if d_deg < 0.01 else 250.0

        haat = compute_haat_from_sampler(site_lat, site_lon, 30.0, valley)
        self.assertIsNotNone(haat)
        # (100 + 30) - 250 = -120 m
        self.assertAlmostEqual(haat, -120.0, places=2)

    def test_coastal_partial_nodata_still_computes(self):
        # Half the radials over ocean (None), half over land at 50 m; site at 120 m
        site_lat, site_lon = 39.0, -74.8

        def coastal(lat: float, lon: float):
            if abs(lat - site_lat) < 0.001 and abs(lon - site_lon) < 0.001:
                return 120.0
            return None if lon > site_lon else 50.0

        haat = compute_haat_from_sampler(site_lat, site_lon, 30.0, coastal)
        self.assertIsNotNone(haat)
        self.assertAlmostEqual(haat, 100.0, places=2)


if __name__ == "__main__":
    unittest.main()
