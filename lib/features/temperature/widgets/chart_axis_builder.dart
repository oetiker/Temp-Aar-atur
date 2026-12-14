/// Value-axis ticks for the temperature charts.
class ChartAxisBuilder {
  static Map<String, List<double>> generateTemperatureTicks(double min, double max) {
    final span = max - min;
    final List<double> majorTicks = [];
    final List<double> minorTicks = [];

    double majorInterval;
    if (span <= 2) {
      majorInterval = 0.5;
    } else if (span <= 10) {
      majorInterval = 1.0;
    } else if (span <= 20) {
      majorInterval = 2.0;
    } else {
      majorInterval = 5.0;
    }

    double minorInterval;
    if (majorInterval == 0.5) {
      minorInterval = 0.1;
    } else if (majorInterval <= 2.0) {
      minorInterval = majorInterval / 5;
    } else {
      minorInterval = majorInterval / 5;
    }

    final startMajor = (min / majorInterval).floor() * majorInterval;
    final endMajor = (max / majorInterval).ceil() * majorInterval;

    for (double major = startMajor; major <= endMajor + majorInterval; major += majorInterval) {
      if (major >= min - majorInterval && major <= max + majorInterval) {
        majorTicks.add(major);
      }
    }

    for (double major = startMajor; major <= endMajor + majorInterval; major += majorInterval) {
      if (major >= min - majorInterval && major <= max + majorInterval) {
        if (major < endMajor) {
          for (int i = 1; i < 5; i++) {
            double minor = major + (i * minorInterval);
            if (minor >= min && minor <= max && !majorTicks.contains(minor)) {
              minorTicks.add(minor);
            }
          }
        }
      }
    }
    
    majorTicks.sort();
    minorTicks.sort();

    return {'major': majorTicks, 'minor': minorTicks};
  }
}