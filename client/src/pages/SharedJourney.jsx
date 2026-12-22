import { useEffect, useState } from 'react';
import { useParams } from 'react-router-dom';
import { Link2Off } from 'lucide-react';
import RouteMap from '../components/RouteMap';
import JourneyStage from '../components/JourneyStage';
import JourneyTopOverlay from '../components/JourneyTopOverlay';
import JourneyDetails from '../components/JourneyDetails';
import PhotoViewer from '../components/PhotoViewer';
import ErrorBoundary from '../components/ErrorBoundary';
import { fetchSharedJourney } from '../api/shares';
import { useAuth } from '../context/AuthContext';
import { UnitsOverride } from '../context/UnitsContext';
import { normalizeUnitPreference } from '../utils/units';
import './SharedJourney.css';

export default function SharedJourney() {
  const { token = '' } = useParams();
  const { user } = useAuth();
  const [shared, setShared] = useState(null);
  const [error, setError] = useState(null);
  const [chosenUnits, setChosenUnits] = useState(null);
  const [viewerId, setViewerId] = useState(null);
  const [replayActive, setReplayActive] = useState(false);

  useEffect(() => {
    let cancelled = false;
    fetchSharedJourney(token)
      .then((data) => {
        if (cancelled) return;
        setShared(data);
        document.title = `${data.journey.name} · Journey`;
      })
      .catch((err) => { if (!cancelled) setError(err); });
    return () => { cancelled = true; };
  }, [token]);

  if (error) {
    return (
      <div className="shared-message">
        <Link2Off size={44} strokeWidth={1.5} aria-hidden="true" />
        <h1>{error.status === 404 ? "This link isn't available" : "Couldn't load this journey"}</h1>
        <p>{error.status === 404 ? 'It has expired or was turned off. Ask for a new one.' : 'Check your connection and reload the page.'}</p>
      </div>
    );
  }
  if (!shared) return <div className="auth-loading"><div className="auth-spinner" /></div>;

  const { journey } = shared;
  const units = normalizeUnitPreference(chosenUnits || user?.unitPreference || shared.unitPreference);

  return (
    <UnitsOverride preference={units} onChange={setChosenUnits}>
      <ErrorBoundary>
        <div id="main-app">
          <div className="full-screen-container">
            <main className="shared-stage">
              <JourneyStage
                routeId={journey.id}
                sidebarCollapsed
                replayActive={replayActive}
                hero={(
                  <>
                    <RouteMap
                      route={journey}
                      sidebarCollapsed
                      weather={journey.weather}
                      fullscreen
                      allowLookups={false}
                      replayActive={replayActive}
                      onReplayClose={() => setReplayActive(false)}
                    />
                    <JourneyTopOverlay
                      route={journey}
                      replayActive={replayActive}
                      onToggleReplay={() => setReplayActive((active) => !active)}
                    />
                    <div className="shared-units" role="group" aria-label="Units">
                      {[['imperial', 'mi'], ['metric', 'km']].map(([id, label]) => (
                        <button key={id} type="button" aria-pressed={units === id} onClick={() => setChosenUnits(id)}>{label}</button>
                      ))}
                    </div>
                  </>
                )}
              >
                <JourneyDetails
                  route={journey}
                  showPhotos={journey.photos.length > 0}
                  onViewPhoto={setViewerId}
                />
              </JourneyStage>
            </main>
          </div>
          <PhotoViewer
            photos={journey.photos}
            currentIndex={journey.photos.findIndex((photo) => photo.id === viewerId)}
            open={viewerId !== null}
            onClose={() => setViewerId(null)}
            onNavigate={(index) => setViewerId(journey.photos[index]?.id ?? null)}
          />
        </div>
      </ErrorBoundary>
    </UnitsOverride>
  );
}
