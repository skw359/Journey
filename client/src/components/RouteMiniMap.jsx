import { useEffect, useRef } from 'react';
import Map from 'ol/Map';
import View from 'ol/View';
import VectorLayer from 'ol/layer/Vector';
import VectorSource from 'ol/source/Vector';
import Feature from 'ol/Feature';
import LineString from 'ol/geom/LineString';
import Point from 'ol/geom/Point';
import { boundingExtent } from 'ol/extent';
import { fromLonLat } from 'ol/proj';
import { defaults as defaultControls } from 'ol/control';
import { Style, Stroke, Fill, Circle as CircleStyle } from 'ol/style';
import { useTheme } from '../context/ThemeContext';
import { createBasemapLayer } from '../utils/basemap';

const ROUTE_STYLE = new Style({ stroke: new Stroke({ color: '#02d87f', width: 3 }) });
const SPOT_STYLE = new Style({
  image: new CircleStyle({
    radius: 7,
    fill: new Fill({ color: '#ffffff' }),
    stroke: new Stroke({ color: '#02d87f', width: 4 }),
  }),
});

/** The whole route, too small to interact with, and one spot on it. */
export default function RouteMiniMap({ coordinates, location }) {
  const { mapTheme } = useTheme();
  const elementRef = useRef(null);
  const mapRef = useRef(null);
  const { lat, lon } = location;

  useEffect(() => {
    const route = new Feature();
    const spot = new Feature();
    route.setStyle(ROUTE_STYLE);
    spot.setStyle(SPOT_STYLE);
    const map = new Map({
      target: elementRef.current,
      layers: [createBasemapLayer(mapTheme), new VectorLayer({ source: new VectorSource({ features: [route, spot] }) })],
      view: new View({ center: [0, 0], zoom: 1 }),
      controls: defaultControls({ zoom: false, rotate: false }),
      interactions: [],
    });
    mapRef.current = { map, route, spot };
    return () => {
      mapRef.current = null;
      map.setTarget(null);
      map.dispose();
    };
  }, [mapTheme]);

  useEffect(() => {
    const { map, route, spot } = mapRef.current;
    const line = coordinates.map(([pointLat, pointLon]) => fromLonLat([pointLon, pointLat]));
    const place = fromLonLat([lon, lat]);
    route.setGeometry(new LineString(line));
    spot.setGeometry(new Point(place));
    map.updateSize();
    map.getView().fit(boundingExtent([...line, place]), { padding: [18, 18, 18, 18], maxZoom: 15 });
  }, [coordinates, lat, lon, mapTheme]);

  return <div ref={elementRef} className="route-mini-map" aria-hidden="true" />;
}
