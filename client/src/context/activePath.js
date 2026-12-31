import { createContext } from 'react';

// The path being navigated to; during a page transition the router still reports the old page.
export const ActivePathContext = createContext(null);
